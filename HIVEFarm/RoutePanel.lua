-- Replaces just the spot list. The header totals keep their normal scope.
local _, ns = ...
local UI, C = ns.UI, ns.UI.COLOR
local layout = ns.Window.Layout

function ns.Window.RoutePanel(parent, back)
    local L = ns.L
    local panel = layout.sectionCard(parent, layout.CONTENT_W, layout.LOWER_H, "")
    panel:SetPoint("TOPLEFT", layout.PAD, layout.ROW_Y)
    panel.head:SetWidth(540)
    panel.head:SetJustifyH("LEFT")
    panel.head:SetWordWrap(false)
    panel.back = UI.Button(panel, 154, 24, L.ROUTE_BACK, "ghost", back)
    panel.back:SetPoint("TOPRIGHT", 0, 0)
    local cols = { L.ROUTE_HEAD, L.ROUTE_TIME, L.STATS_CONFIRMED, L.STATS_AH_EST, L.ROUTE_VALUE, L.ROUTE_ACTIVE, L.ROUTE_CAP }
    local edges = { 12, 237, 335, 429, 525, 615, 708 }
    local colors = { C.text, C.text2, C.okText, C.text2, C.gold, C.text, C.sky }
    local rows, offset = {}, 0
    local function cell(owner, i, y, header)
        local fs = UI.Text(owner, header and 12 or 13, header and C.text3 or colors[i], header and "body" or "strong")
        local left = i == 1
        fs:SetPoint(left and "LEFT" or "RIGHT", owner, "TOPLEFT", edges[i], -y)
        fs:SetJustifyH(left and "LEFT" or "RIGHT")
        fs:SetWidth(left and 164 or i == 2 and 60 or edges[i] - edges[i - 1] - 4)
        fs:SetWordWrap(false)
        return fs
    end
    for i, label in ipairs(cols) do cell(panel, i, 48, true):SetText(label) end
    local note = UI.Text(panel, 12, C.text3, "body")
    note:SetPoint("BOTTOMLEFT", 12, 13)
    note:SetText(L.ROUTE_NOTE)
    local empty = UI.Text(panel, 13, C.text2, "body")
    empty:SetPoint("CENTER")
    empty:SetText(L.ROUTE_EMPTY)
    local function hover(self)
        local r, tip = self.data, _G.GameTooltip
        if not r or not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
        tip:ClearLines()
        UI.TipHeader(tip, ns.RouteValues.Label(r), C.gold)
        local bosses = ns.Routes.BossNames(r)
        if bosses then tip:AddLine(bosses, C.text2[1], C.text2[2], C.text2[3], true) end
        if r.sec then
            UI.TipSpacer(tip)
            for _, sample in ipairs(r.samples) do
                UI.TipRow(tip, ns.FormatDurationShort(sample.sec), ns.RunReview.Amount(sample), C.text2, C.text)
            end
            UI.TipSpacer(tip)
            tip:AddLine(L.ROUTE_MODEL, C.text2[1], C.text2[2], C.text2[3], true)
        else
            tip:AddLine(L.RUN_SAMPLE:format(r.n))
        end
        tip:Show()
    end
    for i = 1, 5 do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(layout.CONTENT_W - 2, 50)
        row:SetPoint("TOPLEFT", 1, -64 - (i - 1) * 51)
        row:EnableMouse(true)
        row:SetScript("OnEnter", hover)
        row:SetScript("OnLeave", layout.hideTip)
        row.fields = {}
        for j = 1, #cols do row.fields[j] = cell(row, j, j == 1 and 16 or 25) end
        row.detail = cell(row, 1, 34, true)
        rows[i] = row
    end
    function panel:Draw()
        empty:SetShown(#self.list == 0)
        for i, row in ipairs(rows) do
            local r = self.list[offset + i]
            row.data = r
            row:SetShown(r ~= nil)
            if r then
                local label, names = ns.RouteValues.Label(r), r.boss
                local fields = row.fields
                ns.Media.SetText(fields[1], names or label)
                local n = r.sec and L.STATS_RUNS_FMT:format(r.n) or L.RUN_SAMPLE:format(r.n)
                ns.Media.SetText(row.detail, names and (label .. " · " .. n) or n)
                for j = 2, #fields do fields[j]:SetShown(r.sec ~= nil) end
                if r.sec then
                    ns.Media.SetText(fields[2], ns.FormatDurationShort(r.sec))
                    ns.Media.SetText(fields[3], ns.FormatGold(r.safe, true))
                    ns.Media.SetText(fields[4], r.est > 0 and ns.FormatGold(r.est, true) or "–")
                    ns.Media.SetText(fields[5], ns.FormatGold(r.copper, true) .. r.star)
                    ns.Media.SetText(fields[6], ns.FormatGPH(r.active) .. L.GPH_UNIT_SHORT .. r.star)
                    ns.Media.SetText(fields[7], ns.FormatGPH(r.cap) .. L.GPH_UNIT_SHORT .. r.star)
                end
            end
        end
    end
    function panel:Refresh(key, name)
        if key ~= self.key then offset = 0 end
        self.key, self.list = key, ns.RouteValues.Rows(key)
        offset = math.min(offset, math.max(0, #self.list - #rows))
        ns.Media.SetText(self.head, ns.Upper(name))
        self:Draw()
    end
    panel.rows = rows
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(self, delta)
        offset = math.max(0, math.min(#self.list - #rows, offset + (delta > 0 and -1 or 1)))
        layout.hideTip()
        self:Draw()
    end)
    return panel
end
