-- Window.lua: Slim, calm 4-tab HIVE Farm window (Session / Stats / Prices / Options), in the look of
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
local burstQueued, burstDirty = false, false
local burstTab, burstReason, burstItem, burstMulti

local function clearBurst()
    burstDirty, burstTab, burstReason, burstItem, burstMulti = false, nil, nil, nil, false
end

-- Window geometry. The body lies between the 53px topbar and the 29px footer.
local WIN_W, WIN_H = 752, 596
local BODY_H = WIN_H - 82
local PAD = 16
local CONTENT_W = WIN_W - PAD * 2
local PAGE_Y = 52 -- content starts below the page title
local KPI_CELL_W = math.floor(CONTENT_W / 4)
local LEFT_W = 408
local RIGHT_W = CONTENT_W - LEFT_W - 16
local KPI_H = 80
local ROW_Y = -(PAGE_Y + KPI_H + 10)
local LOWER_H = BODY_H + ROW_Y - PAD
local HEAD_H = 28 -- a card's caption line, above its box

-- Two columns of settings
local SET_GAP = 16
local SET_LX, SET_LW = PAD, (CONTENT_W - SET_GAP) / 2
local SET_RX, SET_RW = PAD + SET_LW + SET_GAP, SET_LW

local function hideTip()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

local DE_WIDTH = ns.isKorean and 144 or 104

local function ensureWinDeBtn()
    if winDeBtn then return winDeBtn end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return nil end
    if ns.Disenchant and ns.Disenchant.CreateSecureButton then
        winDeBtn = ns.Disenchant.CreateSecureButton("HIVEFarmWinDisenchantBtn", DE_WIDTH, 26)
    end
    return winDeBtn
end

local function pageTitle(parent, text)
    local fs = UI.Text(parent, ns.isKorean and 24 or 28, C.text, "title")
    fs:SetPoint("TOPLEFT", PAD, ns.isKorean and -12 or -13)
    fs:SetText((ns.Upper(text)))
    return fs
end

-- Four numbers in one box, a hairline between them.
local function kpiPanel(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(CONTENT_W, KPI_H)
    box:SetPoint("TOPLEFT", PAD, -PAGE_Y)
    UI.Panel(box, 0, C.night)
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
    box.lbl = UI.Caption(box, title, nil, 13)
    box.lbl:SetPoint("TOPLEFT", 14, ns.isKorean and -7 or -9)
    box.lbl:SetWidth(KPI_CELL_W - 22)

    local size = i == 1 and 26 or 24
    box.val = UI.Text(box, size, valCol, "num")
    box.val:SetPoint("LEFT", 14, ns.isKorean and (i == 1 and 2 or 1) or 1)
    box.val:SetWordWrap(false)
    -- Gold carries the meaning. Silver and copper stay exact, but small beside it.
    box.rest = UI.Text(box, 14, C.text2, "num")
    box.rest:SetPoint("BOTTOMLEFT", box.val, "BOTTOMRIGHT", 5, i == 1 and 3 or 2)
    function box:GetText()
        local rest = self.rest:GetText()
        return self.val:GetText() .. (rest and rest ~= "" and " " .. rest or "")
    end
    function box:SetAmount(text, unit)
        if self._amount == text and self._unit == unit then return end
        if self.unit and self._unit ~= unit then ns.Media.SetText(self.unit, unit) end
        self._amount, self._unit = text, unit
        ns.Media.SetFont(self.val, size, "num")
        local main, rest
        if not unit then main, rest = text:match("^(%S+) (.+)$") end
        ns.Media.SetText(self.val, main or text)
        ns.Media.SetText(self.rest, rest or "")
        -- Normal values fit without a layout pass. Large custom stacks can
        -- have two grouping separators and an estimate marker beside /h.
        if #text < 8 then return end
        local room = KPI_CELL_W - 24
        if unit and unit ~= "" then room = room - 2 - UI.TextWidth(self.unit) end
        if rest then room = room - 5 - UI.TextWidth(self.rest) end
        local width, fitted = UI.TextWidth(self.val), size
        while width > room and fitted > 12 do
            fitted = math.max(12, math.floor(fitted * room / width))
            ns.Media.SetFont(self.val, fitted, "num")
            width = UI.TextWidth(self.val)
        end
    end

    box.sub = UI.Text(box, 12, C.text2, "body")
    box.sub:SetPoint("BOTTOMLEFT", 14, ns.isKorean and 6 or 9)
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

local function emptyList(owner, box, empty, label)
    if empty then
        if not owner.empty then
            owner.empty = UI.Hint(box, 14, C.text2)
            owner.empty:SetPoint("CENTER", 0, -14)
        end
        ns.Media.SetText(owner.empty, label)
    end
    if owner.empty then
        owner.empty:SetShown(empty)
    end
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
            UI.Tint(statusPill.dot, C.ok, 1)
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
            UI.Tint(statusPill.dot, C.amber, 1)
            statusPill.fs:SetText(L.PAUSED)
            statusPill._col = C.amber
            statusPill.fs:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        else
            UI.Tint(statusPill.dot, C.textDim, 1)
            statusPill.fs:SetText(L.READY)
            statusPill._col = C.text3
            statusPill.fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
        end
    end
    -- The four tabs leave 156px to the close button's gutter. Keep the
    -- green running indicator and the entire number on unusually long rates.
    local tw = UI.TextWidth(statusPill.fs)
    if tw > 126 and statusPill._rateStr then
        ns.Media.SetText(statusPill.fs, statusPill._rateStr)
        tw = UI.TextWidth(statusPill.fs)
        if tw > 126 then
            ns.Media.SetText(statusPill.fs, (statusPill._rateStr:gsub("[.,]", "")))
            tw = UI.TextWidth(statusPill.fs)
        end
    end
    local pillW = math.max(66, math.min(152, tw + 26))
    if statusPill._w ~= pillW then
        statusPill._w = pillW
        statusPill:SetWidth(pillW)
    end
end

local pageBuilders = {}
Window.Pages = pageBuilders
Window.Layout = {
    CAP = CAP,
    DE_WIDTH = DE_WIDTH,
    CONTENT_W = CONTENT_W,
    HEAD_H = HEAD_H,
    KPI_CELL_W = KPI_CELL_W,
    LEFT_W = LEFT_W,
    LOWER_H = LOWER_H,
    PAD = PAD,
    PAGE_Y = PAGE_Y,
    RIGHT_W = RIGHT_W,
    ROW_Y = ROW_Y,
    SET_LW = SET_LW,
    SET_LX = SET_LX,
    SET_RW = SET_RW,
    SET_RX = SET_RX,
    WIN_W = WIN_W,
    hideTip = hideTip,
    kpiCard = kpiCard,
    kpiPanel = kpiPanel,
    pageTitle = pageTitle,
    sectionCard = sectionCard,
    emptyList = emptyList,
}

function Window.SessionVisible()
    return frame and frame:IsShown() and activeTab == "session"
end

function Window.SessionOverlay(show)
    if show then return ensureWinDeBtn() end
    return winDeBtn
end

function Window.SelectTab(id, target)
    if not built or not pageBuilders[id] then return end
    if ns.ItemRules then ns.ItemRules.HidePopover() end
    if not pages[id] then pages[id] = pageBuilders[id](body) end
    activeTab = id
    clearBurst()
    if id ~= "session" and winDeBtn then
        ns.Disenchant.HideSecureOverlay(winDeBtn)
    end
    for k, btn in pairs(tabButtons) do
        local on = (k == id)
        if pages[k] and pages[k]:IsShown() ~= on then pages[k]:SetShown(on) end
        if btn._active ~= on then
            btn.line:SetShown(on)
            btn.glow:SetShown(on)
            UI.Tint(btn.icon, on and C.emberRim or C.text3)
            btn._active = on
            if on then
                UI.SetColor(btn.hover, C.emberBg, 0.44)
                btn.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
            else
                UI.SetColor(btn.hover, C.stone2, 0)
                btn.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            end
        end
    end
    refreshStatusPill()
    local page = pages[id]
    if target and page.OpenDetail then page.OpenDetail(target) else page:Refresh() end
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
        clearBurst()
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
    UI.Sheen(top, 28)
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
    statusPill:SetSize(84, 30)
    statusPill:SetPoint("RIGHT", close, "LEFT", -8, 0)
    statusPill.bg = statusPill:CreateTexture(nil, "BACKGROUND")
    statusPill.bg:SetAllPoints(statusPill)
    UI.SetColor(statusPill.bg, C.stone, 0)
    statusPill.dot = UI.Disc(statusPill, 6)
    statusPill.dot:SetPoint("LEFT", 8, 0)
    UI.Tint(statusPill.dot, C.textDim, 1)
    statusPill.fs = UI.Text(statusPill, 12, C.text3, "num")
    statusPill.fs:SetPoint("LEFT", statusPill.dot, "RIGHT", 6, 0)
    statusPill:SetScript("OnClick", function()
        if ns.Tracker then ns.Tracker.TogglePause() end
    end)
    statusPill:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 0.90)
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
        UI.SetColor(self.bg, C.stone, 0)
        hideTip()
    end)
    frame.statusPill = statusPill

    -- Calm borderless ghost Share button shown in topbar on Session tab (replaces hidden statusPill slot)
    shareBtn = CreateFrame("Button", nil, top)
    shareBtn:SetHeight(30)
    shareBtn:SetPoint("RIGHT", close, "LEFT", -8, 0)
    if shareBtn.RegisterForClicks then shareBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    shareBtn.bg = shareBtn:CreateTexture(nil, "BACKGROUND")
    shareBtn.bg:SetAllPoints(shareBtn)
    UI.SetColor(shareBtn.bg, C.stone2, 0)
    shareBtn.fs = UI.Text(shareBtn, 13, C.text2, "strong")
    shareBtn.fs:SetPoint("CENTER", 11, 0)
    ns.Media.SetText(shareBtn.fs, L.BTN_SHARE)
    local shareIcon = UI.Unsnap(shareBtn:CreateTexture(nil, "ARTWORK"))
    shareIcon:SetSize(16, 16)
    shareIcon:SetPoint("RIGHT", shareBtn.fs, "LEFT", -6, 0)
    ns.Media.SetIcon(shareIcon, "share")
    local sw = shareBtn.fs:GetStringWidth()
    if not ns.PlainNum(sw) or sw <= 0 then sw = 60 end
    shareBtn:SetWidth(math.max(76, math.ceil(sw) + 42))
    shareBtn._disabled = false
    shareBtn._hovered = false

    function shareBtn:Paint(hover)
        local on = hover and not self._disabled
        local c = self._disabled and C.textDim or on and C.white or C.text2
        UI.SetColor(self.bg, C.stone2, on and 0.85 or 0)
        UI.Tint(shareIcon, c)
        self.fs:SetTextColor(c[1], c[2], c[3])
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

    -- The icon never replaces the label.
    tabButtons = {}
    local tabDefs = {
        { id = "session", label = L.TAB_SESSION, icon = "stopwatch" },
        { id = "stats",   label = L.TAB_STATS, icon = "chart" },
        { id = "prices",  label = L.TAB_PRICES, icon = "tag" },
        { id = "hud",     label = L.TAB_HUD, icon = "layout" },
    }
    local tabX = 140
    for i = 1, #tabDefs do
        local def = tabDefs[i]
        local b = CreateFrame("Button", nil, top)
        b.fs = UI.Text(b, 14, C.text2, "strong")
        b.fs:SetPoint("CENTER", 13, 1)
        b.icon = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
        b.icon:SetSize(18, 18)
        b.icon:SetPoint("RIGHT", b.fs, "LEFT", -8, -1)
        ns.Media.SetIcon(b.icon, def.icon)
        ns.Media.SetText(b.fs, def.label)
        local width = i == 4 and 104 or (i < 3 and 108 or 94)
        b:SetSize(width, 52)
        b:SetPoint("LEFT", tabX, 0)
        tabX = tabX + width + 2

        b.hover = b:CreateTexture(nil, "BACKGROUND", nil, 1)
        b.hover:SetPoint("TOPLEFT", 1, -1)
        b.hover:SetPoint("BOTTOMRIGHT", -1, 2)
        UI.SetColor(b.hover, C.stone2, 0)
        b.glow = UI.Sheen(b, 30, C.ember)
        b.glow:ClearAllPoints()
        b.glow:SetPoint("BOTTOMLEFT", 1, 2)
        b.glow:SetPoint("BOTTOMRIGHT", -1, 2)
        b.glow:SetTexCoord(0, 1, 1, 0)

        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 10, 0)
        b.line:SetPoint("BOTTOMRIGHT", -10, 0)
        b.line:SetHeight(2)
        UI.SetColor(b.line, C.ember, 1)
        b.line:Hide()

        b:SetScript("OnClick", function()
            local page = pages[def.id]
            if def.id == activeTab and page and page.Back then
                ns.ItemRules.HidePopover()
                page.Back()
            else
                Window.SelectTab(def.id)
            end
        end)
        b:SetScript("OnEnter", function(self)
            if not self._active then
                UI.SetColor(self.hover, C.stone2, 0.65)
                UI.Tint(self.icon, C.white)
                self.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
            end
        end)
        b:SetScript("OnLeave", function(self)
            if not self._active then
                UI.SetColor(self.hover, C.stone2, 0)
                UI.Tint(self.icon, C.text3)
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
    UI.SetColor(footDiv, C.edge, 0.42)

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

function Window.Show(tab, target)
    if not built then build() end
    if not frame then return end
    frame:Show()
    Window.SelectTab(pageBuilders[tab] and tab or activeTab, target)
end

function Window.ShowItemRules()
    Window.Show("prices", "rules")
end

function Window.ShowRoutes(run, fromSession)
    local spot = run and run.key and run.name and {
        key = "inst:" .. run.key, name = run.name, fromSession = fromSession,
    }
    Window.Show("stats", spot)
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

function Window.Refresh(clockOnly, now, knownInside, reason, changedItem)
    if not built or not frame or not frame:IsShown() then return end
    -- A manual refresh or the clock may get here before the queued burst paint.
    if burstDirty then
        local tab, bReason, bItem, bMulti = burstTab, burstReason, burstItem, burstMulti
        clearBurst()
        if tab == activeTab and clockOnly then
            clockOnly = false
            if activeTab == "session" then
                reason = bMulti and (bReason == "money" and "money" or nil) or bReason
                changedItem = bMulti and nil or bItem
            end
        end
    end
    local t = now or ns.Now()
    refreshStatusPill(clockOnly, t)
    if clockOnly and activeTab ~= "session" and activeTab ~= "stats" then return end
    if pages[activeTab] then pages[activeTab]:Refresh(clockOnly, t, knownInside, reason, changedItem) end
end

local function refreshIfTabs(t1, t2, pillOnlyOther)
    if not built or not frame or not frame:IsShown() then return end
    if activeTab == t1 or (t2 and activeTab == t2) then
        Window.Refresh()
    elseif pillOnlyOther then
        if burstDirty and burstTab == activeTab then clearBurst() end
        refreshStatusPill(false, ns.Now())
    end
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() refreshIfTabs("session", "hud") end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() refreshIfTabs("session", "hud") end)
end)

-- Loot, coins and delayed item data often arrive in the same frame. Coalesce
-- visual repaints across all tabs (Session, Stats, StatusPill) to once per frame.
local function paintBurst()
    burstQueued = false
    if not burstDirty then return end
    local tab, reason, item, multi = burstTab, burstReason, burstItem, burstMulti
    clearBurst()
    if not built or not frame or not frame:IsShown() or tab ~= activeTab then return end
    if activeTab == "session" then
        Window.Refresh(false, nil, nil, multi and (reason == "money" and "money" or nil) or reason, multi and nil or item)
    elseif activeTab == "stats" then
        Window.Refresh()
    else
        refreshStatusPill(false, ns.Now())
    end
end

ns.On("TRACKER_UPDATED", function(reason, changedItem)
    if reason == "loot" or reason == "money" or reason == "itemData" then
        if not built or not frame or not frame:IsShown() then return end
        if not burstDirty or burstTab ~= activeTab then
            burstDirty, burstTab = true, activeTab
            burstReason, burstItem, burstMulti = reason, changedItem, false
        elseif not (reason == "money" and burstReason == "money") then
            burstMulti = true
            burstReason, burstItem = nil, nil
        end
        if not burstQueued then
            if C_Timer and type(C_Timer.After) == "function" then
                burstQueued = true
                C_Timer.After(0, paintBurst)
            else
                paintBurst()
            end
        end
        return
    end
    refreshIfTabs("session", "stats", true)
end)
ns.On("LOCKOUTS_CHANGED", function() refreshIfTabs("session") end)
ns.On("FONTS_CHANGED", function()
    if not pages then return end
    for _, page in pairs(pages) do
        if page.kpis then
            for _, box in ipairs(page.kpis) do box._amount = nil end
        end
        if page.ResetWidths then page:ResetWidths() end
    end
    Window.Refresh()
end)
local function refreshSession() refreshIfTabs("session") end
ns.On("DISENCHANT_UPDATED", refreshSession)
ns.On("BAG_CONTEXT_CHANGED", refreshSession)
-- Revaluation already emitted TRACKER_UPDATED for the session and stats.
local function refreshPrices() refreshIfTabs("prices") end
ns.On("PRICES_UPDATED", refreshPrices)
ns.On("PRICE_SOURCES_CHANGED", refreshPrices)
ns.On("HUD_CHANGED", function() refreshIfTabs("hud", "session", true) end)
