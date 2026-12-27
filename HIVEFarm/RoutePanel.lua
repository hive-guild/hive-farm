-- Route comparison belongs to one instance, including its headline rates.
local _, ns = ...
local UI, C = ns.UI, ns.UI.COLOR
local layout = ns.Window.Layout

-- Compare at the precision the player can actually see. Do not pick a
-- winner by a few copper when the table shows two identical rates.
local function showPeak(card, list, field, count, labelOne, labelMany)
    local best
    for _, row in ipairs(list) do
        if row.sec and (not best or row[field] > best[field]) then best = row end
    end
    card:SetShown(best ~= nil)
    if not best then return end
    card.lbl:SetText(ns.Upper(count == 1 and labelOne or labelMany))
    local rate = ns.FormatGPH(best[field])
    local label = best.boss or ns.RouteValues.Label(best)
    local star = best.star
    for _, row in ipairs(list) do
        if row ~= best and row.sec and ns.FormatGPH(row[field]) == rate then
            label = ns.L.ROUTE_TIED
            if row.star == "*" then star = "*" end
        end
    end
    card:SetAmount(rate .. ns.L.GPH_UNIT_SHORT .. star)
    ns.Media.SetText(card.sub, label)
end

local function instanceHeader(panel, parent)
    local L = ns.L
    local strip = layout.kpiPanel(panel)
    strip:ClearAllPoints()
    strip:SetPoint("TOPLEFT", parent, "TOPLEFT", layout.PAD, -layout.PAGE_Y)
    local badge = strip:CreateTexture(nil, "BACKGROUND", nil, 3)
    badge:SetSize(60, 60)
    badge:SetPoint("LEFT", 10, 0)
    UI.SetColor(badge, C.itemEdge)
    panel.zoneIco = UI.Unsnap(strip:CreateTexture(nil, "ARTWORK"))
    panel.zoneIco:SetSize(58, 58)
    panel.zoneIco:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    panel.zoneIco:SetPoint("CENTER", badge, "CENTER", 0, 0)
    panel.vecIco = UI.Unsnap(strip:CreateTexture(nil, "ARTWORK"))
    panel.vecIco:SetSize(32, 32)
    panel.vecIco:SetPoint("CENTER", badge, "CENTER", 0, 0)
    ns.Media.SetIcon(panel.vecIco, "dungeon")
    UI.Tint(panel.vecIco, C.gold)
    panel.instanceName = UI.Text(strip, 20, C.text, "strong")
    panel.instanceName:SetPoint("LEFT", badge, "RIGHT", 14, 8)
    panel.instanceName:SetJustifyH("LEFT")
    panel.instanceName:SetWidth(264)
    panel.instanceName:SetWordWrap(false)
    panel.runs = UI.Text(strip, 13, C.text3, "body")
    panel.runs:SetPoint("LEFT", badge, "RIGHT", 14, -15)
    panel.active = layout.kpiCard(strip, 3, L.ROUTE_MAX_ACTIVE, C.gold)
    panel.cap = layout.kpiCard(strip, 4, L.ROUTE_MAX_CAP, C.sky)
    panel.pending = UI.Text(strip, 13, C.text2, "body")
    panel.pending:SetPoint("RIGHT", -16, 0)
    panel.pending:SetWidth(330)
    panel.pending:SetJustifyH("LEFT")
    panel.pending:SetText(L.ROUTE_EMPTY)
end

function ns.Window.RoutePanel(parent, back)
    local L = ns.L
    local panel = layout.sectionCard(parent, layout.CONTENT_W, layout.LOWER_H, L.ROUTE_NOTE)
    panel:SetPoint("TOPLEFT", layout.PAD, layout.ROW_Y)
    instanceHeader(panel, parent)
    panel.back = UI.ActionButton(panel, 168, 26, "chevron-right", L.ROUTE_BACK, "stone", back)
    ns.Media.MirrorIcon(panel.back.ico)
    panel.back:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -layout.PAD, -15)
    local rows, offset = {}, 0
    local function text(owner, x, y, width, left, color, size)
        local fs = UI.Text(owner, size or 12, color or C.text3, size and "strong" or "body")
        fs:SetJustifyH(left and "LEFT" or "RIGHT")
        fs:SetWidth(width)
        fs:SetWordWrap(false)
        if x then fs:SetPoint(left and "LEFT" or "RIGHT", owner, "TOPLEFT", x, -y) end
        return fs
    end
    local function amounts(owner, heading)
        local y = heading and 46 or 26
        local size = not heading and 13 or nil
        local cells = {
            route = text(owner, 12, heading and y or 16, 136, true, heading and C.text3 or C.text, size and 14),
            safe = text(owner, 235, y, 85, false, heading and C.text3 or C.okText, size),
            est = text(owner, 329, y, 90, false, heading and C.text3 or C.text2, size),
            value = text(owner, nil, nil, 92, false, heading and C.text3 or C.text, size),
        }
        if heading then
            cells.route:SetText(L.ROUTE_HEAD .. " · " .. L.ROUTE_TIME)
            cells.safe:SetText(L.STATS_CONFIRMED)
            cells.est:SetText(L.STATS_AH_EST)
            cells.value:SetText(L.ROUTE_VALUE)
        else
            cells.detail = text(owner, 12, 35, 136, true)
            cells.active = text(owner, 706, 16, 78, false, C.gold, 13)
            cells.cap = text(owner, 706, 35, 78, false, C.sky, 13)
            cells.activeLabel = text(owner, nil, nil, 70)
            cells.capLabel = text(owner, nil, nil, 70)
            cells.activeLabel:SetText(L.ROUTE_ACTIVE)
            cells.capLabel:SetText(L.ROUTE_CAP)
        end
        return cells
    end
    local headers = CreateFrame("Frame", nil, panel)
    headers:SetAllPoints(panel)
    local headings = amounts(headers, true)
    text(headers, 706, 46, 220):SetText(L.KPI_GPH)
    local function arrange(owner, t, safe)
        t.route:SetWidth(safe and 180 or 136)
        t.value:ClearAllPoints()
        t.value:SetPoint("RIGHT", owner, "TOPLEFT", safe and 292 or 425, t.detail and -26 or -46)
        if t.detail then
            t.detail:SetWidth(safe and 180 or 136)
            t.activeLabel:ClearAllPoints()
            t.capLabel:ClearAllPoints()
            t.activeLabel:SetPoint("RIGHT", owner, "TOPLEFT", safe and 372 or 503, -16)
            t.capLabel:SetPoint("RIGHT", owner, "TOPLEFT", safe and 372 or 503, -35)
        end
        t.safe:SetShown(not safe)
        t.est:SetShown(not safe)
    end
    local note = UI.Text(panel, 12, C.text3, "body")
    note:SetPoint("BOTTOMLEFT", 12, 13)
    note:SetText("* " .. L.STATS_LEGEND_AH:gsub("%*$", ""))
    -- Individual visits have no place under a median heading. Once any
    -- route qualifies, keep the full history on hover for all rows.
    local function visitLine(owner, heading)
        local line = CreateFrame("Frame", nil, owner)
        line:SetSize(layout.CONTENT_W - 2, 18)
        local size = not heading and 13 or nil
        line.label = text(line, heading and 12 or nil, 9, heading and 150 or 90, true, heading and C.text3 or C.text2)
        line.time = text(line, nil, nil, 70, false, heading and C.text3 or C.text, size)
        line.safe = text(line, 447, 9, 108, false, heading and C.text3 or C.okText, size)
        line.est = text(line, 572, 9, 116, false, heading and C.text3 or C.text2, size)
        line.amount = text(line, 706, 9, 125, false, heading and C.text3 or C.gold, size)
        if heading then
            line.label:SetText(L.ROUTE_HEAD)
            line.time:SetText(L.ROUTE_TIME)
            line.safe:SetText(L.STATS_CONFIRMED)
            line.est:SetText(L.STATS_AH_EST)
            line:SetPoint("TOPLEFT", 0, -37)
        end
        return line
    end
    local function arrangeVisit(line, safe, heading)
        if line.safeOnly == safe then return end
        line.safeOnly = safe
        if not heading then
            line.label:ClearAllPoints()
            line.label:SetPoint("LEFT", line, "TOPLEFT", safe and 238 or 170, -9)
        end
        line.time:ClearAllPoints()
        line.time:SetPoint("RIGHT", line, "TOPLEFT", safe and 444 or 330, -9)
        line.safe:SetShown(not safe)
        line.est:SetShown(not safe)
    end
    local function visit(row, slot, sample, y)
        local line = row[slot]
        if not sample then
            if line then line:Hide() end
            return
        end
        if not line then
            line = visitLine(row)
            line.label:SetText(slot == "last" and L.RUN_LAST or L.ROUTE_PREVIOUS)
            row[slot] = line
        end
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 0, -y + 9)
        line.time:SetText(ns.FormatDurationShort(sample.sec))
        arrangeVisit(line, panel.safeOnly)
        if not panel.safeOnly then
            local estimate = sample.copper - sample.confirmed
            UI.TableNumber(line.safe, ns.FormatGold(sample.confirmed, true))
            UI.TableNumber(line.est, estimate > 0 and ns.FormatGold(estimate, true) or "–")
        end
        UI.TableNumber(line.amount, ns.RunReview.MeasuredAmount(sample, panel.safeOnly))
        line:Show()
    end
    local function hover(self)
        local r, tip = self.data, _G.GameTooltip
        if not r or not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
        tip:ClearLines()
        UI.TipHeader(tip, ns.RouteValues.Label(r), C.gold)
        local bosses = ns.Routes.BossNames(r)
        if bosses then tip:AddLine(bosses, C.text2[1], C.text2[2], C.text2[3], true) end
        if r.samples and r.samples[1] then
            UI.TipSpacer(tip)
            for _, sample in ipairs(r.samples) do
                local amount = ns.RunReview.MeasuredAmount(sample, panel.safeOnly)
                UI.TipRow(tip, ns.FormatDurationShort(sample.sec), amount, C.text2, C.text)
            end
        end
        if r.sec then
            UI.TipSpacer(tip)
            tip:AddLine(L.ROUTE_MODEL, C.text2[1], C.text2[2], C.text2[3], true)
        else
            tip:AddLine(L.RUN_SAMPLE:format(r.n))
        end
        tip:Show()
    end
    local VISIBLE_ROWS = 5
    local function buildRow(i)
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(layout.CONTENT_W - 2, 52)
        row:SetPoint("TOPLEFT", 1, -62 - (i - 1) * 53)
        row:EnableMouse(true)
        row.light = row:CreateTexture(nil, "BACKGROUND")
        row.light:SetAllPoints(row)
        UI.SetColor(row.light, C.edge2, 0.4)
        row.light:Hide()
        row:SetScript("OnEnter", function(self) self.light:Show(); hover(self) end)
        row:SetScript("OnLeave", function(self) self.light:Hide(); layout.hideTip() end)
        row.fields = amounts(row)
        rows[i] = row
    end
    local function move(step)
        local nextOffset = math.max(0, math.min(#panel.list - #rows, offset + step))
        if nextOffset == offset then return end
        offset = nextOffset
        panel:Draw()
    end
    function panel:Draw()
        local last = math.max(0, #self.list - #rows)
        if last > 0 and not self.pager then
            self.pager = UI.PageSteps(self, move, #rows, 186)
        end
        if self.pager then self.pager:Sync(offset, last) end
        layout.emptyList(self, self, #self.list == 0, L.ROUTE_EMPTY, ns.Media.COMPASS)
        local rateWidth = UI.RateColumnWidth(self.ceiling, 78)
        local barWidth = (self.safeOnly and 316 or 185) - rateWidth
        for i, row in ipairs(rows) do
            local r = self.list[offset + i]
            row.data = r
            row:SetShown(r ~= nil)
            if r then
                local t = row.fields
                local label, names = ns.RouteValues.Label(r), r.boss
                ns.Media.SetText(t.route, names or label)
                local n = r.sec and L.STATS_RUNS_FMT:format(r.n) or L.RUN_SAMPLE:format(r.n)
                local detail = r.sec and (n .. " · " .. ns.FormatDurationShort(r.sec)) or n
                ns.Media.SetText(t.detail, detail)
                local visits = self.showVisits and r.samples
                visit(row, "last", visits and visits[1], r.n == 1 and 26 or 16)
                visit(row, "before", visits and visits[2], 36)
                local ready = r.sec ~= nil
                t.value:SetShown(ready)
                t.active:SetShown(ready)
                t.activeLabel:SetShown(ready)
                t.cap:SetShown(ready)
                t.capLabel:SetShown(ready)
                t.safe:SetShown(ready and not self.safeOnly)
                t.est:SetShown(ready and not self.safeOnly)
                if row.rateWidth ~= rateWidth then
                    row.rateWidth = rateWidth
                    t.active:SetWidth(rateWidth)
                    t.cap:SetWidth(rateWidth)
                end
                UI.RateBar(row, t.active, r.active, self.ceiling, C.gold, nil, barWidth)
                UI.RateBar(row, t.cap, r.cap, self.ceiling, C.sky, nil, barWidth)
                if ready then
                    if not self.safeOnly then
                        UI.TableNumber(t.safe, ns.FormatGold(r.safe, true))
                        UI.TableNumber(t.est, r.est > 0 and ns.FormatGold(r.est, true) or "–")
                    end
                    UI.TableNumber(t.value, ns.FormatGold(r.copper, true) .. r.star)
                    UI.TableNumber(t.active, ns.FormatGPH(r.active) .. L.GPH_UNIT_SHORT .. r.star)
                    UI.TableNumber(t.cap, ns.FormatGPH(r.cap) .. L.GPH_UNIT_SHORT .. r.star)
                end
            end
            if _G.GameTooltip and _G.GameTooltip:IsOwned(row) then
                if r then hover(row) else layout.hideTip() end
            end
        end
    end
    function panel:Refresh(key, name, safeOnly)
        safeOnly = safeOnly == true
        if key ~= self.key then offset = 0 end
        self.key, self.list = key, ns.RouteValues.Rows(key, safeOnly, true)
        local ceiling, count, estimates, ready, earlyEstimate = 0, 0, false, 0, false
        for _, r in ipairs(self.list) do
            count = count + r.n
            if r.sec then
                ceiling = math.max(ceiling, r.active, r.cap)
                ready = ready + 1
                if r.star == "*" then estimates = true end
            elseif not safeOnly and r.samples then
                for _, v in ipairs(r.samples) do
                    if v.copper > v.confirmed then earlyEstimate = true end
                end
            end
        end
        self.showVisits = ready == 0 and count > 0
        if self.showVisits then
            if not self.visits then self.visits = visitLine(self, true) end
            self.visits.amount:SetText(safeOnly and L.STATS_CONFIRMED or L.ROUTE_VALUE)
            arrangeVisit(self.visits, safeOnly, true)
            estimates = earlyEstimate
        end
        if self.visits then self.visits:SetShown(self.showVisits) end
        self.ceiling = ceiling
        local before = #rows
        for i = before + 1, math.min(VISIBLE_ROWS, #self.list) do buildRow(i) end
        if self.safeOnly ~= safeOnly or before ~= #rows then
            self.safeOnly = safeOnly
            arrange(headers, headings, safeOnly)
            for _, row in ipairs(rows) do arrange(row, row.fields, safeOnly) end
        end
        offset = math.min(offset, math.max(0, #self.list - #rows))
        local art = ns.Media.SetZone(self.zoneIco, name, key and "inst:" .. key)
        self.zoneIco:SetShown(art)
        self.vecIco:SetShown(not art)
        ns.Media.SetFont(self.instanceName, 20, "strong")
        ns.Media.SetText(self.instanceName, name)
        local measure = self.instanceName.GetUnboundedStringWidth or self.instanceName.GetStringWidth
        if measure(self.instanceName) > 264 then ns.Media.SetFont(self.instanceName, 16, "strong") end
        self.runs:SetText(count == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(count))
        showPeak(self.active, self.list, "active", ready, L.ROUTE_ACTIVE, L.ROUTE_MAX_ACTIVE)
        showPeak(self.cap, self.list, "cap", ready, L.ROUTE_CAP, L.ROUTE_MAX_CAP)
        self.pending:SetShown(ready == 0 and #self.list > 0)
        note:SetShown(estimates)
        self.head:SetText(ns.Upper(ready > 0 and L.ROUTE_NOTE
            or self.showVisits and L.SEC_RUNS .. " · " .. L.STATS_BEFORE_COSTS or L.SEC_RUNS))
        headers:SetShown(ready > 0)
        self:Draw()
        return count > 0
    end
    panel.rows = rows
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        if ns.PlainNum(delta) then move(delta > 0 and -1 or 1) end
    end)
    return panel
end
