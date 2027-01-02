local _, ns = ...
local Window, UI = ns.Window, ns.UI
local C = UI.COLOR
local CONTENT_W = Window.Layout.CONTENT_W
local HEAD_H = Window.Layout.HEAD_H
local LOWER_H = Window.Layout.LOWER_H
local PAD = Window.Layout.PAD
local ROW_Y = Window.Layout.ROW_Y
local hideTip = Window.Layout.hideTip
local kpiCard = Window.Layout.kpiCard
local kpiPanel = Window.Layout.kpiPanel
local pageTitle = Window.Layout.pageTitle
local sectionCard = Window.Layout.sectionCard

local VISIBLE_ROWS = 7
local ROW_W = CONTENT_W - 2

local whenCache, whenCount = {}, 0
local whenToday, whenCheckMin, whenLocale
local function sessionWhen(rec, now)
    local t = now or ns.Now()
    local min = math.floor(t / 60)
    if min ~= whenCheckMin or ns.L ~= whenLocale then
        local locChanged = ns.L ~= whenLocale
        whenCheckMin, whenLocale = min, ns.L
        local today = type(date) == "function" and date("%Y%m%d", t) or ""
        if today ~= whenToday or locChanged then
            whenToday = today
            whenCache, whenCount = {}, 0
        end
    end
    local at = rec.at
    local hit = whenCache[at]
    if not hit then
        if whenCount >= 64 then whenCache, whenCount = {}, 0 end
        hit = ns.RunReview.When(at)
        whenCache[at] = hit
        whenCount = whenCount + 1
    end
    return hit
end

function Window.Pages.stats(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local view, spotView = "all", "all" -- "all" | "inst" (spots) | "log" (finished sessions)
    -- Sessions run from new to old and compare by rate. Keep the order picked
    -- for the spots so it is still there on the way back.
    local byRate, safeSpots = false, false
    local function spotMetric()
        if byRate then return safeSpots and "safeGph" or "gph" end
        return safeSpots and "confirmed" or "total"
    end
    local confirmClearUntil = 0
    local confirmSpotKey = nil
    local confirmSpotUntil = 0
    local statsOffset = 0
    local dungeon
    local labels = {
        net = ns.Upper(L.KPI_NET),
        total = ns.Upper(L.STATS_TOTAL),
        sessions = ns.Upper(L.SESSIONS_HEAD),
        byZone = ns.Upper(L.STATS_BY_ZONE),
        gross = ns.Upper(L.STATS_BY_ZONE) .. " · " .. ns.Upper(L.STATS_BEFORE_COSTS),
    }
    local function average(rate, key, costs)
        if rate == 0 then return "" end
        return (costs > 0 and L.STATS_AVG_NET or L.STATS_AVG_GPH):format(UI.TickGPH(rate, key))
    end
    local stc = { barWidth = 114 }
    p:SetScript("OnHide", function() confirmSpotKey, confirmClearUntil, confirmSpotUntil = nil, 0, 0 end)

    local title = pageTitle(p, L.TAB_STATS)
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
    local function moveSpots(step)
        local nZones = (stc.snap and stc.snap.zones and #stc.snap.zones)
            or 0
        local maxOff = math.max(0, nZones - VISIBLE_ROWS)
        if maxOff == 0 then return end
        local nextOff = math.max(0, math.min(maxOff, statsOffset + step))
        if nextOff ~= statsOffset then
            confirmSpotKey = nil
            statsOffset = nextOff
            p:DrawRows(ns.Now())
        end
    end
    zBox:SetScript("OnMouseWheel", function(_, delta)
        if ns.PlainNum(delta) then moveSpots(delta > 0 and -1 or 1) end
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

    local function showRoutes(z)
        hideTip()
        dungeon = z
        confirmSpotKey, confirmClearUntil = nil, 0
        if z then
            if not p.routes then
                p.routes = Window.RoutePanel(p, function()
                    if dungeon and dungeon.fromSession then
                        hideTip()
                        dungeon = nil
                        Window.SelectTab("session")
                    else
                        showRoutes(nil)
                    end
                end)
            end
            p.routes.back:SetAction("chevron-right", z.fromSession and L.NAV_SESSION or L.ROUTE_BACK)
        end
        p:Refresh()
    end

    function p.OpenDetail(spot)
        if view == "log" then
            view, statsOffset = spotView, 0
            p.viewSeg:Sync()
            p.filterSeg:Sync()
        end
        showRoutes(spot)
    end
    function p.Back()
        if dungeon then showRoutes(nil)
        elseif view == "log" then p.SetView(spotView) end
    end

    -- A pending confirmation belongs to the list it was given for.
    function p.SetView(v)
        statsOffset, confirmClearUntil, confirmSpotKey = 0, 0, nil
        dungeon = nil
        view = v
        if v ~= "log" then spotView = v end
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
    p.viewSeg:SetPoint("LEFT", title, "RIGHT", 20, 1)

    p.filterSeg = UI.Segmented(zBox, 150, 24, {
        { value = "all",  label = L.STATS_ALL },
        { value = "inst", label = L.STATS_INST_ONLY },
    }, function() return view end, p.SetView)
    p.filterSeg:SetPoint("TOPRIGHT", 0, 0)

    -- The heading supplies the unit so the numbers leave room for long spot names.
    local function heading(label, offset)
        local fs = UI.Text(zBox, 12, C.text3, "body")
        if offset < 0 then fs:SetPoint("RIGHT", zBox, "TOPRIGHT", offset, -HEAD_H - 16)
        else fs:SetPoint("LEFT", zBox, "TOPLEFT", offset, -HEAD_H - 16) end
        fs:SetText(label)
        return fs
    end
    p.colHeads = {
        heading(L.STATS_COL_SPOT, 10), heading(L.STATS_COL_RUNS, 229), heading(L.STATS_COL_SPLIT, 270),
        heading(L.STATS_COL_TYPICAL, -225), heading(L.STATS_COL_RATE, -126), heading(L.STATS_COL_TOTAL, -26),
    }

    -- The headers change only the order. The estimate filter applies to both
    -- columns, the split and the typical run. History keeps its recorded values.
    local function refreshOrder()
        statsOffset, confirmSpotKey, confirmClearUntil = 0, nil, 0
        p:Refresh()
    end
    p.spotBasis = UI.Toggle(p, ns.isKorean and 100 or 156, L.STATS_SAFE_ONLY, nil,
        function() return safeSpots end,
        function(safe)
            safeSpots = safe
            refreshOrder()
        end, 24)
    local function layoutDetail(open)
        if p._detail == open then return end
        p._detail = open
        strip:SetShown(not open)
        zBox:SetShown(not open)
        p.viewSeg:SetShown(not open)
        p.clearBtn:SetShown(not open)
        title:SetText(ns.Upper(open and L.ROUTE_COMPARE or L.TAB_STATS))
        p.spotBasis:ClearAllPoints()
        if open then
            p.spotBasis:SetPoint("TOPRIGHT", -PAD, ROW_Y)
        else
            p.spotBasis:SetPoint("RIGHT", p.filterSeg, "LEFT", -22, 0)
        end
        if p.routes then p.routes:SetShown(open) end
    end

    local sorts = CreateFrame("Frame", nil, zBox)
    p.sortSeg = sorts
    sorts:SetAllPoints(zBox)
    local function sortHeading(i, rate)
        local b = CreateFrame("Button", nil, sorts)
        b:SetSize(94, 26)
        b.fs = p.colHeads[i]
        b:SetPoint("RIGHT", b.fs, "RIGHT", 4, 0)
        b.arrow = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
        b.arrow:SetSize(14, 14)
        b.arrow:SetPoint("RIGHT", b.fs, "LEFT", -3, 0)
        ns.Media.SetIcon(b.arrow, "chevron-down")
        function b:Sync(hover)
            local active = view ~= "log" and byRate == rate
            local ink = active and (safeSpots and C.okText or C.gold) or (hover and C.white or C.text3)
            self.fs:SetTextColor(ink[1], ink[2], ink[3], 1)
            self.arrow:SetShown(active or hover)
            UI.Tint(self.arrow, active and ink or C.white)
        end
        b:SetScript("OnClick", function()
            if view == "log" then return end
            byRate = rate
            refreshOrder()
        end)
        b:SetScript("OnEnter", function(self) self:Sync(true) end)
        b:SetScript("OnLeave", function(self) self:Sync(false) end)
        return b
    end
    sorts.buttons = { sortHeading(6, false), sortHeading(5, true) }
    function sorts:Sync()
        for _, b in ipairs(self.buttons) do b:Sync(false) end
    end

    p.rows = {}
    local function buildRow(i)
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
        r.more = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.more:SetSize(14, 14)
        r.more:SetPoint("LEFT", r, "LEFT", 207, 0)
        ns.Media.SetIcon(r.more, "chevron-right")
        UI.Tint(r.more, C.text3)

        r.when = UI.Text(r, 12, C.text3, "body")
        r.when:SetPoint("BOTTOMLEFT", r.badgeBg, "BOTTOMRIGHT", 9, ns.isKorean and -5 or -2)
        r.when:SetWidth(180)
        r.when:SetJustifyH("LEFT")
        r.when:SetWordWrap(false)

        r.meta = UI.Text(r, 12, C.text3, "body")
        r.meta:SetPoint("LEFT", r, "LEFT", 225, 0)
        r.meta:SetWidth(40)
        r.meta:SetJustifyH("CENTER")

        -- Borderless two-tone stacked bar: Emerald (Safe) + Gold (AH/DE*), no wrapper frame
        r.barBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        r.barBg:SetHeight(4)
        r.barBg:SetPoint("LEFT", r, "LEFT", 270, 0)
        UI.SetColor(r.barBg, C.edge, 0.80)
        r.fillSafe = r:CreateTexture(nil, "ARTWORK")
        r.fillSafe:SetPoint("TOPLEFT", r.barBg, "TOPLEFT", 0, 0)
        r.fillSafe:SetHeight(4)
        UI.SetColor(r.fillSafe, C.ok, 0.95)
        r.fillAH = r:CreateTexture(nil, "ARTWORK")
        r.fillAH:SetHeight(4)
        UI.SetColor(r.fillAH, C.gold, 0.95)

        r.typical = UI.Text(r, 13, C.text2, "num")
        r.typical:SetJustifyH("RIGHT")
        r.typical:SetWordWrap(false)

        r.gph = UI.Text(r, 13, C.text2, "num")
        r.gph:SetPoint("RIGHT", -126, 0)
        r.gph:SetJustifyH("RIGHT")
        r.gph:SetWordWrap(false)

        r.val = UI.Text(r, 13, C.gold, "num")
        r.val:SetPoint("RIGHT", -26, 0)
        r.val:SetWidth(92)
        r.val:SetJustifyH("RIGHT")
        r.val:SetWordWrap(false)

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

        r.del = UI.IconButton(r, 18, "close", C.text3, C.emberRim, requestRemoveSpot, true, r)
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

        UI.RowClick(r, r, function(self, btn)
            if btn == "RightButton" then
                requestRemoveSpot()
            elseif self._zone and self._zone.log and type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                ns.Tracker.ShareSummary(nil, "log", self._zone.log)
            elseif self._zone and self._zone.isInstance and not self._zone.log and not IsShiftKeyDown() then
                showRoutes({ key = self._zone.key, name = self._zone.name })
            end
        end)

        local function showSessionTip(self, z, tip)
            local rec = z.log
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            local zTex = ns.Media.ZoneIcon(z.name, z.key)
            UI.TipHeader(tip, z.name, C.gold, sessionWhen(rec), C.text3, zTex, zTex ~= nil)
            UI.TipRow(tip, L.GOLD_RECEIVED, ns.FormatCoins(rec.received or 0), C.text2, C.okText)
            UI.TipSpacer(tip)
            UI.AddBreakdown(tip, z, true)
            if (rec.pending or 0) > 0 then
                UI.TipRow(tip, L.PRICE_OPEN, tostring(rec.pending), C.text2, C.amber)
            end
            UI.TipSpacer(tip)
            UI.TipRow(tip, L.KPI_TIME, ns.FormatDuration(rec.elapsed, true), C.text2, C.text)
            if z.effectiveGph then
                UI.TipRow(tip, L.EFFECTIVE, ns.FormatGPH(z.effectiveGph) .. L.GPH_UNIT_SHORT .. " (" .. ns.FormatDuration(rec.effective, true) .. ")", C.text2, C.sky)
                tip:AddLine(L.EFFECTIVE_NOTE, C.text3[1], C.text3[2], C.text3[3], true)
            end
            if rec.spots and #rec.spots > 1 then
                for _, spot in ipairs(rec.spots) do
                    UI.TipRow(tip, spot.name, ns.FormatDuration(spot.sec, true), C.text3, C.text2)
                end
            end
            if rec.char then UI.TipRow(tip, L.RUN_TIP_CHAR, rec.char, C.text2, C.text2) end
            UI.TipSpacer(tip)
            local chan = ns.Tracker.ShareChannelLabel(ns.Tracker.ResolveShareChannel(nil))
            UI.TipHint(tip, L.TIP_KEY_SHIFT, ("%s (%s)"):format(L.SESSIONS_SHARE, chan))
            UI.TipHint(tip, L.TIP_KEY_RCLICK, L.SESSIONS_REMOVE)
            tip:Show()
        end

        function r:ShowDetails()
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
                UI.TipRow(tip, L.STATS_CONFIRMED, ns.FormatGold(z.confirmed, true), C.text2, C.okText)
                if (z.ahEstCopper or 0) > 0 then
                    UI.TipRow(tip, L.STATS_TIP_AH_LBL, ns.FormatGold(z.ahEstCopper, true), C.text2, C.amber)
                end
                if (z.elapsed or 0) > 0 then
                    UI.TipRow(tip, L.STATS_TIP_TIME_LBL, ns.FormatDuration(z.elapsed, true), C.text2, C.text)
                end
                if z.elapsed >= 60 then
                    local star = (z.ahEstCopper or 0) > 0 and "*" or ""
                    UI.TipRow(tip, L.STATS_TIP_TOTAL_GPH_LBL .. star,
                        ns.FormatGPH(z.gph or 0) .. L.GPH_UNIT_SHORT, C.text2, UI.MoneyColor(z.gph or 0, true))
                end
                if (z.runs or 0) > 0 then
                    if z.isInstance and z.avgPerRun and z.measuredRuns > 0 then
                        local avgTime = z.avgRunSec and ns.FormatDuration(z.avgRunSec) or "--:--"
                        UI.TipRow(tip, L.STATS_TIP_RUNS_LBL,
                            L.STATS_TIP_RUNS_AVG_FMT:format(z.measuredRuns, ns.FormatGold(z.avgPerRun or 0, true), avgTime),
                            C.text2, C.text)
                        if z.elapsed >= 60 and z.capGph then
                            UI.TipRow(tip, L.STATS_TIP_CAP5_LBL,
                                ns.FormatGPH(z.capGph) .. L.GPH_UNIT_SHORT, C.text2, C.sky)
                        end
                    else
                        UI.TipRow(tip, L.STATS_TIP_RUNS_LBL,
                            z.runs == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(z.runs), C.text2, C.text)
                    end
                end
                local shared = z.key == "inst:209" and ns.Mine.Shared()
                if shared then
                    local runs = shared.runs == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(shared.runs)
                    local value = ns.FormatGold(shared.copper)
                    if shared.seconds >= 60 then
                        value = value .. " · " .. ns.FormatGold(shared.copper * 3600 / shared.seconds) .. L.GPH_UNIT_SHORT
                    end
                    UI.TipSpacer(tip)
                    UI.TipRow(tip, "Die Mine · " .. runs, value, C.text2, C.gold)
                end
                UI.TipSpacer(tip)
                if z.isInstance then UI.TipHint(tip, L.TIP_KEY_LCLICK, L.ROUTE_COMPARE) end
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_REMOVE_SPOT)
                tip:Show()
            end
        end
        r:SetScript("OnEnter", r.ShowDetails)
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

    local estNote = UI.Text(zBox, 12, C.text3, "body")
    estNote:SetPoint("BOTTOMLEFT", 10, 11)
    estNote:SetText("* " .. L.STATS_LEGEND_AH:gsub("%*$", ""))
    p.legend = { dotSafe = dotSafe, lblSafe = lblSafe, dotAH = dotAH, lblAH = lblAH, estNote = estNote }

    local function updateRowBars(r, z, maxMetric)
        local bw = stc.barWidth
        local safeMetric = byRate and z.safeGph or z.confirmed
        local ahMetric = safeSpots and 0 or (byRate and math.max(0, z.gph - safeMetric) or z.ahEstCopper)
        local safeW = math.floor(bw * (safeMetric / maxMetric) + 0.5)
        local ahW = math.floor(bw * (ahMetric / maxMetric) + 0.5)
        if safeW > bw then safeW = bw end
        if safeW + ahW > bw then ahW = math.max(0, bw - safeW) end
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
                local avgStr = average(avgGph, avgKey, st.costs)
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
            if firstSecond and UI.RateColumnWidth(safeSpots and az.safeGph or az.gph, 90) > stc.rateWidth then return false end
            if byRate and ns.Tracker.ZoneMoved(zones, idx, spotMetric()) then return false end
            local rowIdx = idx - statsOffset
            if rowIdx >= 1 and rowIdx <= #p.rows then
                local r = p.rows[rowIdx]
                local shownGph = safeSpots and az.safeGph or az.gph
                if firstSecond or shownGph ~= r._lastShownGph then
                    r._lastShownGph = shownGph
                    local gKey = UI.GphDisplayKey(shownGph)
                    if firstSecond or gKey ~= r._lastGphKey then
                        r._lastGphKey = gKey
                        local gStr = zEl >= 60 and (UI.TickGPH(shownGph, gKey) .. L.GPH_UNIT_SHORT) or "--"
                        if gStr ~= r._lastGphStr then
                            r._lastGphStr = gStr
                            UI.TableNumber(r.gph, gStr)
                        end
                        local gCol = safeSpots and C.okText
                            or (shownGph > 0 and UI.MoneyColorNum(shownGph, byRate) or C.text3)
                        if gCol ~= r._lastGphCol then
                            r._lastGphCol = gCol
                            r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                        end
                    end
                end
            end
            if byRate then
                local topMetric = zones[1][spotMetric()]
                local maxMetric = (topMetric > 0) and topMetric or 1
                stc.maxMetric = maxMetric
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

    function p:DrawRows(nowArg)
        local st = stc.snap
        if not st or not st.zones then return end
        local now = nowArg or ns.Now()
        local zones = st.zones
        local isLog = stc.isLog
        local safeOnly = stc.safeOnly
        local sortBy = stc.sortBy
        local sumZone = stc.sumZone or 0
        local maxMetric = stc.maxMetric or 1
        local rateWidth = stc.rateWidth or 90
        local typicalRight = stc.typicalRight or -225
        local bw = stc.barWidth or 114

        for i = #p.rows + 1, math.min(VISIBLE_ROWS, #zones) do buildRow(i) end
        local maxStatsOff = math.max(0, #zones - VISIBLE_ROWS)
        if statsOffset > maxStatsOff then statsOffset = maxStatsOff end
        if statsOffset < 0 then statsOffset = 0 end
        if maxStatsOff > 0 and not p.pager then
            p.pager = UI.PageSteps(zBox, moveSpots, VISIBLE_ROWS, 352)
            p.range = UI.Text(zBox, 12, C.text2, "num")
            p.range:SetPoint("RIGHT", p.pager.up, "LEFT", -5, 0)
        end
        if p.pager then
            p.pager:Sync(statsOffset, maxStatsOff)
            p.range:SetShown(maxStatsOff > 0)
            if maxStatsOff > 0 then p.range:SetText(L.LOOT_RANGE_FMT:format(statsOffset + 1, statsOffset + VISIBLE_ROWS, #zones)) end
        end

        for i = 1, #p.rows do
            local r = p.rows[i]
            local z = zones[statsOffset + i]
            local previous = r._zone
            local changed = (previous and (previous.log or previous.key)) ~= (z and (z.log or z.key))
            if changed then UI.RebindRow(r) end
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
                    ns.Media.SetIcon(r.vecIco, "dungeon")
                    r.vecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
                    r.vecIco:Show()
                    r.zoneIco:Hide()
                    r.ico = r.vecIco
                    r.badgeBorder:SetColor(C.itemEdge, 0.95)
                else
                    ns.Media.SetIcon(r.vecIco, "world")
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
                        r.name:SetPoint("TOPLEFT", r.badgeBg, "TOPRIGHT", 9, ns.isKorean and 5 or 2)
                    else
                        r.name:SetPoint("LEFT", r.badgeBg, "RIGHT", 9, 0)
                    end
                    r.when:SetShown(isLog)
                    r.name:SetWordWrap(not isLog)
                end
                if isLog then
                    local whenStr = sessionWhen(z.log, now)
                    if r._whenStr ~= whenStr or r._whenEl ~= z.elapsed then
                        r._whenStr, r._whenEl = whenStr, z.elapsed
                        local duration = z.elapsed < 60 and ns.FormatDuration(z.elapsed) or ns.FormatMinutes(math.floor(z.elapsed / 60 + 0.5))
                        r.when:SetText(whenStr .. " · " .. duration)
                    end
                end
                r.name:SetText(z.name or "?")
                local routes = not isLog and z.isInstance
                r.more:SetShown(routes and true or false)
                r.name:SetWidth(routes and 160 or 180)
                if (z.runs or 0) > 0 then
                    r.meta:SetText(tostring(z.runs))
                else
                    r.meta:SetText(z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD)
                end

                if r._typicalRight ~= typicalRight then
                    r._typicalRight = typicalRight
                    r._lastSafeW, r._lastAhW, r._lastAhOff = nil, nil, nil
                    r.barBg:SetWidth(bw)
                    r.gph:SetWidth(rateWidth)
                    r.typical:ClearAllPoints()
                    r.typical:SetPoint("RIGHT", typicalRight, 0)
                    r.typical:SetWidth(math.min(102, ROW_W + typicalRight - 270))
                end
                r.barBg:SetShown(not isLog)
                local priced = isLog and (z.log.pending or 0) == 0
                UI.RateBar(r, r.gph, priced and z.gph, maxMetric, C.gold, 11)
                if isLog then
                    r.fillAH:Hide()
                    r.fillSafe:Hide()
                    r._lastSafeW, r._lastAhW, r._lastAhOff = 0, 0, 0
                else
                    updateRowBars(r, z, maxMetric)
                end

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
                UI.TableNumber(r.typical, typical)
                r.typical:SetTextColor(sampleCol[1], sampleCol[2], sampleCol[3], 1)
                local total = safeOnly and z.confirmed or z.total
                local share = (sumZone > 0) and math.floor(total * 100 / sumZone + 0.5) or 0
                r._sharePct = share
                local shownGph = safeOnly and z.safeGph or (z.gph or 0)
                local gKey = UI.GphDisplayKey(shownGph)
                local gStr = z.elapsed >= 60 and (UI.TickGPH(shownGph, gKey) .. L.GPH_UNIT_SHORT) or "--"
                if isLog and z.elapsed >= 60 and z.ahEstCopper > 0 then gStr = gStr .. "*" end
                if isLog and (z.log.pending or 0) > 0 then gStr = L.PRICE_OPEN end
                UI.TableNumber(r.gph, gStr)
                local gCol = safeOnly and C.okText
                    or (shownGph > 0 and UI.MoneyColorNum(shownGph, sortBy == "gph") or C.text3)
                r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                r._lastShownGph, r._lastGphKey, r._lastGphStr, r._lastGphCol = shownGph, gKey, gStr, gCol
                local vCol = safeOnly and C.okText or (total > 0 and UI.MoneyColorNum(total, sortBy == "total") or C.text3)
                r.val:SetTextColor(vCol[1], vCol[2], vCol[3], 1)
                UI.TableNumber(r.val, ns.FormatGold(total, true))
                local isSpotConf = (confirmSpotKey == (z.log or z.key)) and (now < confirmSpotUntil)
                r:ShowDelete((r.IsMouseOver and r:IsMouseOver()) or false)
                UI.SetColor(r.hl, isSpotConf and C.emberBg or C.stone3, isSpotConf and 0.65 or 0)
                r.del:SetPalette(C.stone2, 0, C.edge, C.emberRim, isSpotConf and C.emberRim or C.text3, C.emberRim, 0)
                if changed and _G.GameTooltip and _G.GameTooltip:IsOwned(r) then r:ShowDetails() end
            else
                r._lastShownGph, r._lastGphKey, r._lastGphStr, r._lastGphCol = nil, nil, nil, nil
                r:Hide()
            end
        end
    end

    function p:Refresh(clockOnly, nowArg)
        local now = nowArg or ns.Now()
        if clockOnly and (dungeon or tickStats(now)) then return end
        layoutDetail(dungeon ~= nil)
        if dungeon then
            local hasRuns = p.routes:Refresh(dungeon.key:match("^inst:(.*)$"), dungeon.name, safeSpots)
            p.spotBasis:SetShown(hasRuns)
            p.spotBasis:Sync()
            return
        end
        if confirmClearUntil > 0 and now >= confirmClearUntil then
            confirmClearUntil = 0
        end
        if confirmSpotKey and now >= confirmSpotUntil then
            confirmSpotKey = nil
            confirmSpotUntil = 0
        end

        local isLog = view == "log"
        local safeOnly = not isLog and safeSpots
        local sortBy = isLog and "gph" or spotMetric()
        local st = ns.Tracker.GetLifetimeStats(now, view == "inst", sortBy, true)
        local spotCount = st.spotCount
        if isLog then st.zones = ns.RunReview.SessionRows() end
        local zones = st.zones
        local hasAny = #zones > 0 or not isLog and ((st.total or 0) > 0 or (st.elapsed or 0) > 0)
        local peak, sumZone = 0, 0
        for i = 1, #zones do
            local z = zones[i]
            sumZone = sumZone + (safeOnly and z.confirmed or z.total)
            peak = math.max(peak, math.abs(safeOnly and z.safeGph or z.gph))
        end
        local rateWidth = UI.RateColumnWidth(peak, 90)
        local extra = rateWidth - 90
        local typicalRight = -225 - extra
        local bw = 114 - extra

        local clearArmed = now < confirmClearUntil
        UI.SyncClearButton(p.clearBtn, clearArmed,
            isLog and L.SESSIONS_RESET_CONFIRM or L.STATS_RESET_CONFIRM, not hasAny)
        p.clearBtn:SetShown(hasAny or clearArmed)

        -- Safe + AH/DE always adds up to Total, less the costs named under it.
        -- One tile without silver means all of them go without.
        local wholeStats = math.max(math.abs(st.total or 0), st.confirmed or 0, st.ahEstCopper or 0, st.costs or 0) >= 10000000
        local dispTotal, dispSafe, dispAH, costs, precision = UI.FitTiles(st.confirmed, st.ahEstCopper, st.costs, wholeStats)

        p.kpis[1]:SetAmount(UI.PartText(dispTotal, precision))
        p.kpis[1].lbl:SetText(st.costs > 0 and labels.net or labels.total)
        local totCol = (st.total ~= 0) and UI.MoneyColorNum(st.total, true) or C.textDim
        p.kpis[1].val:SetTextColor(totCol[1], totCol[2], totCol[3], 1)
        local spotSub = (spotCount == 0 and "") or (spotCount == 1 and L.STATS_SPOT_ONE or L.STATS_SPOTS_FMT:format(spotCount))
        if st.costs > 0 then
            spotSub = L.STATS_COSTS_NOTE:format(UI.PartText(costs, precision))
        end
        p.kpis[1].sub:SetText(spotSub)

        p.kpis[2]:SetAmount(UI.PartText(dispSafe, precision))
        local safePct = (st.gross > 0) and math.floor(st.confirmed * 100 / st.gross + 0.5) or 0
        p.kpis[2].sub:SetText(st.gross > 0 and L.STATS_SHARE_SUB:format(safePct) or "")

        p.kpis[3]:SetAmount(UI.PartText(dispAH, precision))
        local ahCol = (st.ahEstCopper > 0) and UI.MoneyColorNum(st.ahEstCopper, false) or C.textDim
        p.kpis[3].val:SetTextColor(ahCol[1], ahCol[2], ahCol[3], 1)
        local ahPct = 100 - safePct
        -- Same place as in the Session tab, so the costs above stay readable.
        p.kpis[3].sub:SetText(st.pendingCount > 0 and (L.PRICE_PENDING .. " · " .. st.pendingCount)
            or (st.gross > 0 and L.STATS_SHARE_SUB:format(ahPct) or ""))

        p.kpis[4].val:SetText(UI.TickDuration(st.elapsed, true))
        local avgKey = UI.GphDisplayKey(st.avgGph)
        local avgStr = average(st.avgGph, avgKey, st.costs)
        p.kpis[4].sub:SetText(avgStr)
        local avgCol = (st.avgGph ~= 0) and UI.MoneyColorNum(st.avgGph, false) or C.text3
        p.kpis[4].sub:SetTextColor(avgCol[1], avgCol[2], avgCol[3], 1)

        local empty = #zones == 0
        Window.Layout.emptyList(p, zBox, empty,
            isLog and L.SESSIONS_EMPTY or view == "inst" and L.STATS_EMPTY_INST or L.STATS_EMPTY)
        for i = 1, #p.colHeads do p.colHeads[i]:SetShown(#zones > 0 and (not isLog or i ~= 3)) end
        zBox.head:SetText(isLog and labels.sessions or (st.costs > 0 and labels.gross or labels.byZone))
        p.colHeads[1]:SetText(isLog and L.SESSION_LABEL or L.STATS_COL_SPOT)
        p.colHeads[4]:SetText(isLog and L.GOLD_RECEIVED or L.STATS_COL_TYPICAL)
        p.colHeads[5]:SetText(L.STATS_COL_RATE)
        if stc.headRight ~= typicalRight then
            stc.headRight = typicalRight
            p.colHeads[4]:ClearAllPoints()
            p.colHeads[4]:SetPoint("RIGHT", zBox, "TOPRIGHT", typicalRight, -HEAD_H - 16)
        end
        local leg = p.legend
        leg.estNote:SetShown(isLog and not empty)
        leg.dotSafe:SetShown(not isLog and not empty)
        leg.dotAH:SetShown(not isLog and not empty and not safeOnly)
        leg.lblSafe:SetShown(not isLog and not empty)
        leg.lblAH:SetShown(not isLog and not empty and not safeOnly)
        p.sortSeg:SetShown(not isLog and not empty)
        p.filterSeg:SetShown(not isLog)

        p.spotBasis:SetShown(not isLog and not empty)
        p.spotBasis:Sync()
        local valueHeading = L.STATS_COL_TOTAL
        if isLog and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables) then
            valueHeading = L.NET_VALUE
        end
        p.colHeads[6]:SetText(valueHeading)
        p.colHeads[3]:SetText(isLog and L.EFFECTIVE or safeOnly and L.STATS_CONFIRMED or L.STATS_COL_SPLIT)
        local topMetric = zones[1] and (zones[1][sortBy] or 0) or 0
        if isLog then
            topMetric = 0
            local best
            for i = 1, #zones do
                -- Half a minute with one lucky drop is not a record.
                if (zones[i].log.pending or 0) == 0 and zones[i].elapsed >= 600 and (not best or zones[i].gph > best.gph) then best = zones[i] end
                if (zones[i].log.pending or 0) == 0 then
                    topMetric = math.max(topMetric, zones[i].gph)
                end
            end
            p.footnote:SetText(best and best.gph > 0 and #zones > 1
                and L.SESSIONS_BEST:format(ns.FormatGPH(best.gph) .. L.GPH_UNIT_SHORT, best.name) or "")
        else
            p.footnote:SetText("")
        end
        local maxMetric = (topMetric > 0) and topMetric or 1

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

        stc.valid = true
        stc.snap = st
        stc.snapAt = now
        stc.isLog = isLog
        stc.safeOnly = safeOnly
        stc.sortBy = sortBy
        stc.sumZone = sumZone
        stc.maxMetric = maxMetric
        stc.rateWidth = rateWidth
        stc.typicalRight = typicalRight
        stc.barWidth = bw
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

        p:DrawRows(now)
        p.sortSeg:Sync()
        p.viewSeg:Sync()
        p.filterSeg:Sync()
    end
    return p
end
