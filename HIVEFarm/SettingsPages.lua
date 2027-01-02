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

local function isEnchanter()
    return ns.Disenchant and ns.Disenchant.IsEnchanter and ns.Disenchant.IsEnchanter() or false
end

local function expanderButton(parent, width, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 28)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    UI.SetColor(b.bg, C.stone, 1)
    b.border = UI.Border(b, C.edge, 0.75)

    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    b.ico:SetSize(14, 14)
    b.ico:SetPoint("LEFT", 10, 0)
    ns.Media.SetIcon(b.ico, "chevron-right")
    UI.Tint(b.ico, C.text2)

    b.fs = UI.Text(b, 13, C.text2, "strong")
    b.fs:SetPoint("LEFT", b.ico, "RIGHT", 7, 0)
    b.fs:SetPoint("RIGHT", -10, 0)
    b.fs:SetJustifyH("LEFT")
    b.fs:SetWordWrap(false)

    function b:SetState(open, text)
        ns.Media.SetIcon(self.ico, open and "chevron-down" or "chevron-right")
        ns.Media.SetText(self.fs, text)
    end

    b:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 1)
        self.border:SetColor(C.edge2, 0.90)
        self.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        UI.Tint(self.ico, C.white)
    end)
    b:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.stone, 1)
        self.border:SetColor(C.edge, 0.75)
        self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        UI.Tint(self.ico, C.text2)
    end)
    b:SetScript("OnClick", onClick)
    return b
end

local FONT_VISIBLE, FONT_ROW_H, FONT_MENU_W, FONT_MENU_PAD = 8, 26, 196, 4
local fontMenu
local menuEscSwapped, menuEscInserted = false, false

-- Share the UISpecialFrames slot with HIVEFarmWindow while a settings menu is open
-- so pressing ESC dismisses only the dropdown without closing the Options window.
local function syncMenuEscapeSlot(name, open)
    if type(UISpecialFrames) ~= "table" then return end
    if open then
        if menuEscSwapped or menuEscInserted then return end
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "HIVEFarmWindow" then
                rawset(UISpecialFrames, i, name)
                menuEscSwapped = true
                return
            end
        end
        table.insert(UISpecialFrames, name)
        menuEscInserted = true
    else
        if menuEscSwapped then
            for i = 1, #UISpecialFrames do
                if UISpecialFrames[i] == name then
                    rawset(UISpecialFrames, i, "HIVEFarmWindow")
                    break
                end
            end
            menuEscSwapped = false
        elseif menuEscInserted then
            for i = #UISpecialFrames, 1, -1 do
                if UISpecialFrames[i] == name then
                    table.remove(UISpecialFrames, i)
                    break
                end
            end
            menuEscInserted = false
        end
    end
end

local openMenu
local function settingsMenu(name)
    local m = CreateFrame("Frame", name, UIParent)
    m:SetFrameStrata("DIALOG")
    if m.SetFrameLevel then m:SetFrameLevel(120) end
    m:EnableMouse(true)
    if m.SetClampedToScreen then m:SetClampedToScreen(true) end
    m:Hide()

    m.keyline = UI.OuterKeyline(m, 0.90)
    m.bg = m:CreateTexture(nil, "BACKGROUND")
    m.bg:SetAllPoints(m)
    UI.SetColor(m.bg, C.void, 1)
    m.border = UI.Border(m, C.edge2, 0.92)

    m:SetScript("OnEvent", function(self, event, button)
        if event == "GLOBAL_MOUSE_UP" then
            if ns.PlainStr(button) and button == "LeftButton" then
                self:UnregisterEvent(event)
                local owner = self._dismissOwner
                self._dismissOwner = nil
                if C_Timer and C_Timer.After then
                    C_Timer.After(0, function()
                        if owner then owner._dismissing = nil end
                    end)
                elseif owner then
                    owner._dismissing = nil
                end
            end
            return
        end
        local over = self.IsMouseOver and self:IsMouseOver()
        if not ns.Plain(over) or over then return end
        local owner = self._owner
        if owner and ns.PlainStr(button) and button == "LeftButton" then
            local onOwner = owner.IsMouseOver and owner:IsMouseOver()
            if ns.Plain(onOwner) and onOwner then
                owner._dismissing = true
                self._dismissOwner = owner
                self:RegisterEvent("GLOBAL_MOUSE_UP")
            end
        end
        self:Hide()
    end)

    m:SetScript("OnShow", function(self)
        openMenu = self
        syncMenuEscapeSlot(name, true)
        self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end)
    m:SetScript("OnHide", function(self)
        openMenu = nil
        syncMenuEscapeSlot(name, false)
        self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
        local cb = self._onClose
        self._owner, self._onClose = nil, nil
        if cb then cb() end
    end)

    function m:Present(owner, onClose, x)
        if openMenu and openMenu ~= self then openMenu:Hide() end
        self._owner, self._onClose = owner, onClose
        self:ClearAllPoints()
        local bottom = owner and owner.GetBottom and owner:GetBottom()
        if ns.PlainNum(bottom) and bottom > 0 and bottom < self:GetHeight() + 16 then
            self:SetPoint("BOTTOMRIGHT", owner, "TOPRIGHT", x or 0, 4)
        else
            self:SetPoint("TOPRIGHT", owner, "BOTTOMRIGHT", x or 0, -4)
        end
        self:Show()
    end
    return m
end

local function ensureFontMenu()
    if fontMenu then return fontMenu end
    local m = settingsMenu("HIVEFarmFontMenu")
    m:EnableMouseWheel(true)

    local track = m:CreateTexture(nil, "BORDER")
    track:SetWidth(4)
    track:SetPoint("TOPRIGHT", -4, -FONT_MENU_PAD)
    track:SetPoint("BOTTOMRIGHT", -4, FONT_MENU_PAD)
    UI.SetColor(track, C.stone2, 0.9)
    track:Hide()
    m.track = track

    local thumb = m:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(4)
    UI.SetColor(thumb, C.edge2, 0.95)
    thumb:Hide()
    m.thumb = thumb

    m.rows = {}
    m._entries, m._offset = {}, 0

    local function paintRow(row)
        local active = row._key ~= nil and row._key == (ns.db and ns.db.hud and ns.db.hud.font or "")
        UI.SetColor(row.bg, row._hovered and C.stone2 or C.stone, row._hovered and 0.85 or (active and 0.70 or 0))
        local tc = active and C.gold or (row._hovered and C.white or C.text)
        row.fs:SetTextColor(tc[1], tc[2], tc[3], 1)
        row.check:SetShown(active)
    end

    local function renderRows()
        local entries = m._entries
        local total = #entries
        local shown = math.min(FONT_VISIBLE, total)
        local scrollable = total > FONT_VISIBLE
        local maxOff = math.max(0, total - FONT_VISIBLE)
        m._offset = math.max(0, math.min(maxOff, m._offset or 0))
        local rowW = FONT_MENU_W - FONT_MENU_PAD * 2 - (scrollable and 8 or 0)
        for i = 1, FONT_VISIBLE do
            local row = m.rows[i]
            local entry = entries[m._offset + i]
            if entry and i <= shown then
                row._key = entry.key
                row:SetWidth(rowW)
                ns.Media.SetFont(row.fs, 13, "strong", "", entry.path)
                ns.Media.SetText(row.fs, entry.label)
                paintRow(row)
                row:Show()
            else
                row._key = nil
                ns.Media.UnwatchFont(row.fs)
                row:Hide()
            end
        end
        track:SetShown(scrollable)
        thumb:SetShown(scrollable)
        if scrollable then
            local trackH = shown * FONT_ROW_H
            local thumbH = math.max(20, math.floor(trackH * FONT_VISIBLE / total + 0.5))
            local travel = math.max(0, trackH - thumbH)
            local top = FONT_MENU_PAD + (maxOff > 0 and math.floor(travel * m._offset / maxOff + 0.5) or 0)
            thumb:SetHeight(thumbH)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", m, "TOPRIGHT", -4, -top)
        end
    end

    for i = 1, FONT_VISIBLE do
        local row = CreateFrame("Button", nil, m)
        row:SetSize(FONT_MENU_W - FONT_MENU_PAD * 2, FONT_ROW_H)
        row:SetPoint("TOPLEFT", FONT_MENU_PAD, -FONT_MENU_PAD - (i - 1) * FONT_ROW_H)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp") end
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints(row)
        UI.SetColor(row.bg, C.stone, 0)

        row.check = UI.Unsnap(row:CreateTexture(nil, "ARTWORK"))
        row.check:SetSize(12, 12)
        row.check:SetPoint("LEFT", 6, 0)
        ns.Media.SetIcon(row.check, "check")
        UI.Tint(row.check, C.gold)
        row.check:Hide()

        row.fs = UI.Text(row, 13, C.text, "strong")
        row.fs:SetPoint("LEFT", 22, 0)
        row.fs:SetPoint("RIGHT", -8, 0)
        row.fs:SetJustifyH("LEFT")
        row.fs:SetWordWrap(false)

        row:SetScript("OnEnter", function(self) self._hovered = true; paintRow(self) end)
        row:SetScript("OnLeave", function(self) self._hovered = false; paintRow(self) end)
        row:SetScript("OnClick", function(self)
            if self._key ~= nil then
                ns.SetHudFont(self._key)
            end
            m:Hide()
        end)
        m.rows[i] = row
    end

    m:HookScript("OnHide", function(self)
        for i = 1, #self.rows do
            ns.Media.UnwatchFont(self.rows[i].fs)
        end
    end)

    m:SetScript("OnMouseWheel", function(_, delta)
        if not ns.PlainNum(delta) or #m._entries <= FONT_VISIBLE then return end
        m._offset = m._offset + (delta > 0 and -2 or 2)
        renderRows()
    end)

    function m:Open(owner, onClose)
        self._entries = ns.Media.ListHudFonts()
        local cur = ns.db and ns.db.hud and ns.db.hud.font or ""
        local activeIdx = 1
        for i, entry in ipairs(self._entries) do
            if entry.key == cur then activeIdx = i; break end
        end
        local shown = math.min(FONT_VISIBLE, #self._entries)
        local menuH = shown * FONT_ROW_H + FONT_MENU_PAD * 2
        self:SetSize(FONT_MENU_W, menuH)
        self._offset = math.max(0, math.min(math.max(0, #self._entries - FONT_VISIBLE), activeIdx - math.floor(FONT_VISIBLE / 2)))
        renderRows()
        self:Present(owner, onClose)
    end

    fontMenu = m
    return m
end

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

    -- Left: installed auction sources in priority order, with Vendor pinned as the final fallback.
    local ROW_H = 30
    local srcCount, movableCount = 1, 0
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
        if not dragFrom or movableCount < 2 then return end
        local topY = (srcBox.GetTop and srcBox:GetTop()) or nil
        local relY
        if ns.PlainNum(cursorY) and ns.PlainNum(topY) and topY > 0 then
            relY = topY - cursorY
        else
            relY = (dragFrom - 0.5) * ROW_H
        end
        local clampedY = math.max(0, math.min((movableCount - 1) * ROW_H, relY - ROW_H / 2))
        dragGhost:ClearAllPoints()
        dragGhost:SetPoint("TOPLEFT", srcBox, "TOPLEFT", 0, -math.floor(clampedY + 0.5))

        local target = math.max(1, math.min(movableCount, math.floor(relY / ROW_H) + 1))
        dragTarget = target
        if target ~= dragFrom then
            dropLine:ClearAllPoints()
            dropLine:SetPoint("TOPLEFT", 0, 1 - (target < dragFrom and target - 1 or target) * ROW_H)
            dropLine:Show()
        else
            dropLine:Hide()
        end
    end

    -- Rows count only what is installed. Vendor stays pinned as the last fallback.
    local function moveSource(from, to)
        local a, b = p.srcRows[from], p.srcRows[to]
        if from == to or from < 1 or from > movableCount or to < 1 or to > movableCount or not a or not b then return end
        ns.Prices.MovePriorityTo(a._prio, b._prio)
    end

    local function cancelDrag()
        if not dragFrom then return end
        if p.srcRows[dragFrom] then p.srcRows[dragFrom]:SetAlpha(1) end
        dragFrom, dragTarget = nil, nil
        p:SetScript("OnUpdate", nil)
        if dragGhost then dragGhost:Hide() end
        if dropLine then dropLine:Hide() end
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
        if not r or not r._key or r._key == "vendor" or movableCount < 2 then return end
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

        local function hover(on)
            local movable = r._key ~= nil and r._key ~= "vendor"
            UI.Tint(r.grip, on and C.text2 or C.textDim)
            UI.SetColor(r.bg, C.stone2, on and movable and not dragFrom and 0.55 or 0)
            r.upBtn:SetAlpha(on and movable and 1 or 0)
            r.downBtn:SetAlpha(on and movable and 1 or 0)
        end
        local function enter(self)
            hover(true)
            local tip = _G.GameTooltip
            if not tip or dragFrom then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, r.name:GetText(), C.gold)
            local hint = r._key == "vendor" and L.PRICE_VENDOR_FALLBACK or L.PRICE_HINT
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
        sw:HookScript("OnEnter", function() hover(true) end)
        sw:HookScript("OnLeave", leave)
        r.onBtn = sw
        r.downBtn:SetPoint("RIGHT", -UI.BOX_PAD - 38, 0)
        r.upBtn:SetPoint("RIGHT", r.downBtn, "LEFT", -2, 0)
        hover(false)

        p.srcRows[i] = r
        return r
    end

    -- Only offer TSM pricing while TSM is active.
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
    }
    p.tsmSeg = UI.Segmented(sView, LW, 28, tsmOptions, function() return ns.db.prices.tsmSource end, function(v)
        ns.db.prices.tsmSource = v
        ns.Prices.Refresh()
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

    -- Right: everyday cost deductions on top, expert valuation rules collapsed underneath.
    local costs = UI.Box(sView, RX, -PAGE_Y, RW, L.SEC_COSTS_FEES)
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

    local qLbl = UI.Caption(sView, L.OPT_MIN_QUALITY)
    qLbl:SetPoint("TOPLEFT", costs, "BOTTOMLEFT", 0, -18)
    p.qSeg = UI.Segmented(sView, RW, 28, {
        { value = 0, label = L.QUALITY_0, dotColor = UI.QUALITY[0] },
        { value = 1, label = L.QUALITY_1, dotColor = UI.QUALITY[1] },
        { value = 2, label = L.QUALITY_2, dotColor = UI.QUALITY[2] },
        { value = 3, label = L.QUALITY_3, dotColor = UI.QUALITY[3] },
    }, function() return ns.db.prices.minQuality end, function(v)
        ns.db.prices.minQuality = v
    end)
    p.qSeg:SetPoint("TOPLEFT", qLbl, "BOTTOMLEFT", 0, -6)

    local advOpen = false
    p.advBtn = expanderButton(sView, RW, function()
        advOpen = not advOpen
        p:Refresh()
    end)
    p.advBtn:SetPoint("TOPLEFT", p.qSeg, "BOTTOMLEFT", 0, -16)

    local advBox = UI.Box(sView, 0, 0, RW)
    advBox:ClearAllPoints()
    advBox:SetPoint("TOPLEFT", p.advBtn, "BOTTOMLEFT", 0, -4)
    advBox:Hide()
    p.advBox = advBox

    p.tAH = advBox:Add(UI.Toggle(advBox, advBox.inner, L.OPT_AH_CUT, nil,
        function() return ns.db.prices.deductAHCut end,
        function(v)
            ns.db.prices.deductAHCut = v
            ns.Prices.Refresh()
        end, 32))
    p.tTrashBoE = advBox:Add(UI.Toggle(advBox, advBox.inner, L.OPT_TRASH_BOE, nil,
        function() return ns.db.prices.protectTrashBoE ~= false end,
        function(v)
            ns.db.prices.protectTrashBoE = v
            ns.Prices.Refresh()
        end, 32))
    p.tBoP = advBox:Add(UI.Toggle(advBox, advBox.inner, L.OPT_BOP_DE, L.OPT_BOP_DE_SUB,
        function() return ns.db.prices.bopUseDisenchant end,
        function(v)
            ns.db.prices.bopUseDisenchant = v
            ns.Prices.Refresh()
        end, 44))

    local profitWrap = CreateFrame("Frame", nil, advBox)
    profitWrap:SetSize(advBox.inner, 50)
    local profitLbl = UI.Caption(profitWrap, L.OPT_MIN_PROFIT)
    profitLbl:SetPoint("TOPLEFT", 0, 0)
    p.profitLbl = profitLbl
    local profitCap = ns.Upper(L.OPT_MIN_PROFIT)
    local margins = {
        { value = 0,  label = "0%" },
        { value = 5,  label = "5%" },
        { value = 20, label = "20%" },
    }
    p.profitSeg = UI.Segmented(profitWrap, advBox.inner, 28, margins, ns.Prices.GetMinProfitPct, function(v)
        ns.db.prices.deMinMarginPct = v
        ns.Prices.Refresh()
    end)
    p.profitSeg:SetPoint("TOPLEFT", 0, -20)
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
    advBox:Add(profitWrap, 58)

    local lastSrcCount, lastTsmActive, lastAdvOpen, lastEnch = nil, nil, nil, nil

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
        local tsmActive, vendorPrio = false, nil
        srcCount = 0
        for i = 1, #prio do
            local key = prio[i]
            if key == "vendor" then
                vendorPrio = i
            elseif ns.Prices.IsInstalled(key) then
                srcCount = srcCount + 1
                local r = sourceRow(srcCount)
                local on = ns.db.prices.enabled[key] ~= false
                if r._key ~= key or r._prio ~= i then
                    if dragFrom then cancelDrag() end
                    UI.RebindRow(srcBox)
                end
                r._key, r._prio, r._belowVendor = key, i, false
                if key == "tsm" then tsmActive = on end
                r.rank:SetText(tostring(srcCount))
                r.name:SetText(L[SOURCE_NAMES[key]] or key)
                local nc = on and C.text or C.text3
                r.name:SetTextColor(nc[1], nc[2], nc[3], 1)
                r:SetAlpha(dragFrom == srcCount and 0.35 or 1)
                r.onBtn:Show()
                r.onBtn:Sync(false)
                r:Show()
            end
        end
        movableCount = srcCount
        srcCount = srcCount + 1
        local vr = sourceRow(srcCount)
        if vr._key ~= "vendor" or vr._prio ~= (vendorPrio or srcCount) then
            if dragFrom then cancelDrag() end
            UI.RebindRow(srcBox)
        end
        vr._key, vr._prio, vr._belowVendor = "vendor", vendorPrio or #prio, false
        vr.rank:SetText(tostring(srcCount))
        vr.name:SetText(L.SRC_VENDOR)
        vr.name:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        vr:SetAlpha(1)
        vr.onBtn:Hide()
        vr.grip:Hide()
        vr.upBtn:Hide()
        vr.downBtn:Hide()
        vr:Show()

        for i = srcCount + 1, #p.srcRows do
            if p.srcRows[i]._key then
                if dragFrom then cancelDrag() end
                UI.RebindRow(srcBox)
            end
            p.srcRows[i]._key, p.srcRows[i]._prio, p.srcRows[i]._belowVendor = nil, nil, nil
            p.srcRows[i]:Hide()
        end
        for i = 1, movableCount do
            p.srcRows[i].upBtn:SetShown(i > 1)
            p.srcRows[i].downBtn:SetShown(i < movableCount)
            p.srcRows[i].grip:SetShown(movableCount > 1)
        end
        p.tsmHint:SetShown(tsmActive and not ns.Prices.IsTSMSourceValid(ns.db.prices.tsmSource))
        p.tsmSeg:Sync()

        local ench = isEnchanter()
        if srcCount ~= lastSrcCount or tsmActive ~= lastTsmActive then
            lastSrcCount, lastTsmActive = srcCount, tsmActive
            srcBox:SetHeight(srcCount * ROW_H)
            p.tsmLbl:SetShown(tsmActive)
            p.tsmSeg:SetShown(tsmActive)
            if tsmActive then
                local y = -PAGE_Y - 20 - srcCount * ROW_H
                tsmLbl:ClearAllPoints()
                tsmLbl:SetPoint("TOPLEFT", LX, y - 18)
            end
        end
        if advOpen ~= lastAdvOpen or ench ~= lastEnch then
            lastAdvOpen, lastEnch = advOpen, ench
            p.tBoP:SetShown(ench)
            p.advBtn:SetState(advOpen, L.OPT_ADVANCED:format(ench and 4 or 3))
            advBox:SetShown(advOpen)
            if advOpen then advBox:Reflow() end
        end

        p.tAH:Sync()
        p.tRep:Sync()
        p.tCons:Sync()
        p.tBoP:Sync()
        p.tTrashBoE:Sync()
        local marginPct = ns.Prices.GetMinProfitPct()
        local isPreset = marginPct == 0 or marginPct == 5 or marginPct == 20
        profitLbl:SetText(isPreset and profitCap or (profitCap .. " · " .. marginPct .. "%"))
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

    pageTitle(p, L.TAB_HUD)
    p.tShow = UI.Toggle(p, 140, L.HUD_VISIBLE, nil, function() return ns.db.hud.shown end,
        function(v) ns.HUD.SetShown(v) end, 28)
    p.tShow:SetPoint("TOPRIGHT", -Window.Layout.PAD - UI.BOX_PAD, -14)

    local function groupBelow(previous, caption)
        local group = UI.Box(p, 0, 0, previous:GetWidth(), caption)
        group:ClearAllPoints()
        group:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -30)
        return group
    end

    local look = UI.Box(p, LX, -PAGE_Y, LW, L.SEC_HUD_MODE)
    p.modeSeg = UI.Segmented(look, look.inner, 28, {
        { value = "compact", label = L.MODE_COMPACT, icon = "tile" },
        { value = "micro", label = L.MODE_MICRO, icon = "micro" },
    }, function() return ns.db.hud.mode end, function(v)
        ns.HUD.SetMode(v)
    end)
    look:Add(p.modeSeg, 42)

    p.scaleSl = UI.PercentSlider(look, look.inner, L.OPT_SCALE, 70, 150, 100,
        function() return ns.db.hud.scale end,
        function(v) ns.db.hud.scale = v; changed() end,
        function(v) return (v < 90 and L.SCALE_SMALL or "%d%%"):format(v) end)
    look:Add(p.scaleSl, 48)

    p.alphaSl = UI.PercentSlider(look, look.inner, L.OPT_OPACITY, 0, 100, 90,
        function() return ns.db.hud.bgAlpha end,
        function(v) ns.db.hud.bgAlpha = v; changed() end)
    look:Add(p.alphaSl, 48)

    p.tFrame = look:Add(UI.Toggle(look, look.inner, L.OPT_FRAMELESS, nil,
        function() return ns.db.hud.frameless end,
        function(v) ns.db.hud.frameless = v; changed() end))

    local fontRow = look:Add(UI.Row(look, look.inner, L.OPT_HUD_FONT, 38))
    p.fontRow = fontRow
    local fontBtn = CreateFrame("Button", "HIVEFarmHudFontBtn", fontRow)
    fontBtn:SetSize(FONT_MENU_W, 26)
    fontBtn:SetPoint("RIGHT", 0, 0)
    if fontBtn.RegisterForClicks then fontBtn:RegisterForClicks("LeftButtonUp") end
    fontBtn.bg = fontBtn:CreateTexture(nil, "BACKGROUND")
    fontBtn.bg:SetAllPoints(fontBtn)
    UI.SetColor(fontBtn.bg, C.stone2, 1)
    fontBtn.border = UI.Border(fontBtn, C.edge2, 0.90)
    fontBtn.ico = UI.Unsnap(fontBtn:CreateTexture(nil, "ARTWORK"))
    fontBtn.ico:SetSize(12, 12)
    fontBtn.ico:SetPoint("RIGHT", -7, 0)
    ns.Media.SetIcon(fontBtn.ico, "chevron-down")
    UI.Tint(fontBtn.ico, C.text2)
    fontBtn.fs = UI.Text(fontBtn, 13, C.text, "body")
    fontBtn.fs:SetPoint("LEFT", 9, 0)
    fontBtn.fs:SetPoint("RIGHT", -24, 0)
    fontBtn.fs:SetJustifyH("LEFT")
    fontBtn.fs:SetWordWrap(false)
    p.fontBtn = fontBtn

    local function isFontMenuOpen()
        return fontMenu ~= nil and fontMenu:IsShown() and fontMenu._owner == fontBtn
    end
    local function syncFontButton()
        local key = ns.db and ns.db.hud and ns.db.hud.font or ""
        local _, available = ns.Media.HudFontPath(key)
        local open = isFontMenuOpen()
        local label = key ~= "" and key or L.FONT_DEFAULT
        ns.Media.SetText(fontBtn.fs, label)
        local tc = (key ~= "" and not available) and C.amber or (fontBtn._hovered and C.white or C.text)
        fontBtn.fs:SetTextColor(tc[1], tc[2], tc[3], 1)
        ns.Media.SetIcon(fontBtn.ico, open and "chevron-up" or "chevron-down")
        UI.Tint(fontBtn.ico, (open or fontBtn._hovered) and C.white or C.text2)
        UI.SetColor(fontBtn.bg, (open or fontBtn._hovered) and C.stone3 or C.stone2, 1)
        fontBtn.border:SetColor(open and C.gold or (fontBtn._hovered and C.text3 or C.edge2), 0.95)
    end
    fontBtn:SetScript("OnEnter", function(self)
        self._hovered = true
        syncFontButton()
        local tip = _G.GameTooltip
        if not tip then return end
        local key = ns.db and ns.db.hud and ns.db.hud.font or ""
        local _, available = ns.Media.HudFontPath(key)
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.OPT_HUD_FONT, C.gold, key ~= "" and key or L.FONT_DEFAULT, C.text)
        if key ~= "" and not available then
            tip:AddLine(L.FONT_MISSING_TIP, C.amber[1], C.amber[2], C.amber[3], true)
        else
            tip:AddLine(L.TIP_HUD_FONT, C.text2[1], C.text2[2], C.text2[3], true)
        end
        tip:Show()
    end)
    fontBtn:SetScript("OnLeave", function(self)
        self._hovered = false
        syncFontButton()
        hideTip()
    end)
    fontBtn:SetScript("OnClick", function(self)
        if self._dismissing then return end
        hideTip()
        if isFontMenuOpen() then
            fontMenu:Hide()
            return
        end
        ensureFontMenu():Open(self, syncFontButton)
        syncFontButton()
    end)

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
    p.tLock = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_LOCK_HUD, nil,
        function() return ns.db.hud.locked end,
        function(v) ns.db.hud.locked = v; changed() end))
    p.tMini = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_MINIMAP, nil,
        function() return ns.db.minimap.show end,
        function(v)
            ns.db.minimap.show = v
            if ns.MinimapButton then ns.MinimapButton.Refresh() end
        end))

    -- Right: everyday HUD choices on top, granular element toggles collapsed below.
    local shown = UI.Box(p, RX, -PAGE_Y, RW, L.SEC_HUD_PARTS)
    p.tLoot = shown:Add(UI.Toggle(shown, shown.inner, L.PART_LOOT, nil,
        function() return ns.db.hud.showLootTicker end,
        function(v) ns.db.hud.showLootTicker = v; changed() end))
    local lockRow = shown:Add(UI.Row(shown, shown.inner, L.PART_LOCKOUTS, 36))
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
    p.tRare = drops:Add(UI.Toggle(drops, drops.inner, L.RARE_ALERT, nil,
        function() return ns.db.hud.rareAlert end,
        function(v) ns.Rares.SetEnabled(v); p:Refresh() end, 36))
    p.tRare.label:SetWidth(drops.inner - 228)
    p.tRare.tip = L.RARE_TIP
    local tones = { chime = L.RARE_CHIME, double = L.RARE_DOUBLE, tick = L.RARE_TICK }
    local volumes = { soft = L.RARE_SOFT, normal = L.RARE_NORMAL, off = L.LOCK_OFF }
    local rareMenu
    local function syncRareButton()
        local hud = ns.db.hud
        local open = rareMenu and rareMenu:IsShown()
        p.rareSettings:SetAction(open and "chevron-up" or "chevron-down", tones[hud.rareTone] .. " · " .. volumes[hud.rareVolume])
    end
    local function buildRareMenu()
        local m = settingsMenu("HIVEFarmRareMenu")
        local pad, width = UI.BOX_PAD, drops.inner
        local inner = width - 2 * pad
        m:SetSize(width, 174)
        local function choices(y, icon, title, key, values, names)
            local mark = UI.Unsnap(m:CreateTexture(nil, "ARTWORK"))
            mark:SetSize(14, 14)
            mark:SetPoint("TOPLEFT", pad, -y + 1)
            ns.Media.SetIcon(mark, icon)
            UI.Tint(mark, C.text2)
            UI.Caption(m, title):SetPoint("LEFT", mark, "RIGHT", 5, 0)
            local opts = {}
            for i, v in ipairs(values) do opts[i] = { value = v, label = names[v] } end
            local seg = UI.Segmented(m, inner, 28, opts, function() return ns.db.hud[key] end, function(v)
                ns.db.hud[key] = v
                syncRareButton()
                ns.Rares.PlaySound()
            end)
            seg:SetPoint("TOPLEFT", pad, -y - 18)
            return seg
        end
        m.rareTone = choices(12, "bell", L.RARE_TONE, "rareTone", { "chime", "double", "tick" }, tones)
        m.rareVolume = choices(70, "volume", L.RARE_VOLUME, "rareVolume", { "soft", "normal", "off" }, volumes)
        local function position(center)
            m:Hide()
            ns.Rares.Preview(center)
        end
        m.move = UI.Button(m, inner / 2 + 4, 28, L.RARE_MOVE, "stone", function() position(false) end)
        m.move:SetPoint("BOTTOMLEFT", pad, pad)
        m.center = UI.Button(m, inner / 2 - 12, 28, L.RARE_CENTER, "stone", function() position(true) end)
        m.center:SetPoint("BOTTOMRIGHT", -pad, pad)
        return m
    end
    local switchSpace = 46
    p.rareSettings = UI.ActionButton(p.tRare, 174, 26, "chevron-down", "", "stone", function(owner)
        if owner._dismissing or UI.InputLocked() then return end
        hideTip()
        if rareMenu and rareMenu:IsShown() then return rareMenu:Hide() end
        rareMenu = rareMenu or buildRareMenu()
        rareMenu.rareTone:Sync()
        rareMenu.rareVolume:Sync()
        rareMenu:Present(owner, syncRareButton, switchSpace)
        syncRareButton()
    end)
    p.rareSettings:SetPoint("RIGHT", -switchSpace, 0)
    p.tDrop = drops:Add(UI.Toggle(drops, drops.inner, L.PART_DROP_ALERT, nil,
        function() return ns.db.hud.dropAlert end,
        function(v) ns.db.hud.dropAlert = v; changed() end))
    local dropRow = drops:Add(UI.Row(drops, drops.inner, L.PART_DROP_FROM, 36))
    p.dropRow = dropRow
    local dropUnit = UI.Text(dropRow, 13, C.gold, "strong")
    dropUnit:SetPoint("RIGHT", 0, 0)
    dropUnit:SetText("g")

    local dropEb = UI.EditBox(dropRow, "HIVEFarmDropAlertInput")
    dropEb:SetNumeric(true)
    dropEb:SetMaxLetters(5)
    dropEb:SetSize(80, 22)
    dropEb:SetPoint("RIGHT", dropUnit, "LEFT", -5, 0)
    if dropEb.SetTextInsets then dropEb:SetTextInsets(6, 7, 0, 0) end
    dropEb:SetJustifyH("RIGHT")
    ns.Media.SetFont(dropEb, 13, "num")
    dropEb:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    local dropBg = dropEb:CreateTexture(nil, "BACKGROUND")
    dropBg:SetAllPoints(dropEb)
    UI.SetColor(dropBg, C.void, 0.95)
    local dropBorder = UI.Border(dropEb, C.edge2, 0.95)

    local function syncDrop()
        local val = tostring(ns.db.hud.dropAlertGold or 20)
        if dropEb:GetText() ~= val then dropEb:SetText(val) end
    end
    dropEb:HookScript("OnEditFocusGained", function(self)
        if UI.InputLocked() then
            self:ClearFocus()
            return
        end
        self._initialDrop = ns.db.hud.dropAlertGold
        dropBorder:SetColor(C.gold, 0.95)
        if self.HighlightText then self:HighlightText() end
    end)
    dropEb:HookScript("OnEditFocusLost", function(self)
        local initial = self._initialDrop
        self._initialDrop = nil
        dropBorder:SetColor(C.edge2, 0.95)
        if initial == ns.db.hud.dropAlertGold and not UI.InputLocked() then
            ns.SetDropAlertGold(self:GetText())
        end
        syncDrop()
    end)
    dropEb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    dropEb:SetScript("OnEscapePressed", function(self)
        self._initialDrop = nil
        self:ClearFocus()
    end)
    dropEb:SetScript("OnEnter", function(self)
        if not (self.HasFocus and self:HasFocus()) then
            dropBorder:SetColor(C.text3, 0.95)
        end
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.PART_DROP_ALERT, C.gold)
        tip:AddLine(L.TIP_DROP_INPUT, C.text2[1], C.text2[2], C.text2[3], true)
        tip:Show()
    end)
    dropEb:SetScript("OnLeave", function(self)
        if not (self.HasFocus and self:HasFocus()) then
            dropBorder:SetColor(C.edge2, 0.95)
        end
        hideTip()
    end)
    p.dropInput = dropEb

    p:SetScript("OnHide", function()
        dropEb:ClearFocus()
        ns.Rares.EndPreview()
        if rareMenu then rareMenu:Hide() end
        if isFontMenuOpen() then fontMenu:Hide() end
    end)

    local moreOpen = false
    p.moreBtn = expanderButton(p, RW, function()
        moreOpen = not moreOpen
        p:Refresh()
    end)
    p.moreBtn:SetPoint("TOPLEFT", drops, "BOTTOMLEFT", 0, -14)

    local moreBox = UI.Box(p, 0, 0, RW)
    moreBox:ClearAllPoints()
    moreBox:SetPoint("TOPLEFT", p.moreBtn, "BOTTOMLEFT", 0, -4)
    moreBox:Hide()
    p.moreBox = moreBox

    local parts = {
        { key = "showSessionTotal", label = L.PART_TOTAL },
        { key = "showSplit",        label = L.PART_SPLIT, tileOnly = true },
        { key = "showRunTimer",     label = L.PART_RUN },
        { key = "showResetBtn",     label = L.PART_RESET },
        { key = "showBagActions",   label = L.PART_BAG_ACTIONS },
        { key = "showDisenchant",   label = L.PART_DE, enchanterOnly = true },
    }
    p.partToggles = {}
    p.partDefs = parts
    for i = 1, #parts do
        local def = parts[i]
        p.partToggles[i] = moreBox:Add(UI.Toggle(moreBox, moreBox.inner, def.label, nil,
            function() return ns.db.hud[def.key] end,
            function(v) ns.db.hud[def.key] = v; changed() end, 28))
    end

    local lastMicro, lastFrame, lastDrop, lastMoreOpen, lastEnch
    function p:Refresh()
        local isMicro = (ns.db.hud.mode == "micro")
        local isFrameless = ns.db.hud.frameless and true or false
        local drop = ns.db.hud.dropAlert
        local ench = isEnchanter()
        if lastMicro ~= isMicro or lastFrame ~= isFrameless or lastDrop ~= drop or lastMoreOpen ~= moreOpen or lastEnch ~= ench then
            lastMicro, lastFrame, lastDrop, lastMoreOpen, lastEnch = isMicro, isFrameless, drop, moreOpen, ench
            p.alphaSl:SetShown(not isFrameless)
            p.tLoot:SetShown(not isMicro)
            dropRow:SetShown(drop)
            look:Reflow()
            shown:Reflow()
            drops:Reflow()
            local visibleMore = 0
            for i, def in ipairs(parts) do
                local show = (not def.tileOnly or not isMicro) and (not def.enchanterOnly or ench)
                p.partToggles[i]:SetShown(show)
                if show then visibleMore = visibleMore + 1 end
            end
            p.moreBtn:SetState(moreOpen, L.OPT_MORE_HUD:format(visibleMore))
            moreBox:SetShown(moreOpen)
            if moreOpen then moreBox:Reflow() end
        end
        p.tShow:Sync()
        p.modeSeg:Sync()
        p.scaleSl:Sync()
        p.alphaSl:SetSoftDisabled(isFrameless)
        p.tFrame:Sync()
        syncFontButton()
        p.tLock:Sync()
        p.tMini:Sync()
        p.tAutoPause:Sync()
        p.tAutoStart:Sync()
        p.tLoot:Sync()
        p.lockSeg:Sync()
        p.tDrop:Sync()
        local inC = UI.InputLocked()
        p.tRare:Sync()
        local hud = ns.db.hud
        p.rareSettings:SetShown(hud.rareAlert)
        p.rareSettings:SetSoftDisabled(inC)
        if rareMenu and (inC or not hud.rareAlert) then rareMenu:Hide() end
        syncRareButton()
        if dropEb:HasFocus() and (inC or dropEb._initialDrop ~= ns.db.hud.dropAlertGold or not drop) then
            dropEb:ClearFocus()
        end
        if dropEb:IsEnabled() ~= (not inC) then dropEb:SetEnabled(not inC) end
        if not dropEb:HasFocus() then syncDrop() end
        for i = 1, #p.partToggles do
            p.partToggles[i]:Sync()
        end
    end
    return p
end
