local _, ns = ...
local HUD, UI, C = ns.HUD, ns.UI, ns.UI.COLOR
local view = HUD.View
local CAP = view.CAP
local FRAMELESS_META_COL = view.FRAMELESS_META_COL
local PLAY_HOVER_OK = view.PLAY_HOVER_OK
local TILE_W = view.TILE_W
local applyRunIcon = view.applyRunIcon
local clearJunk = view.clearJunk
local clickJunk = view.clickJunk
local createGoalEditBox = view.createGoalEditBox
local getHudAction = view.getHudAction
local goalProgress = view.goalProgress
local handleNewSessionClick = view.handleNewSessionClick
local hideTip = view.hideTip
local hudCache = view.hudCache
local makePipTrack = view.makePipTrack
local measureTextW = view.measureTextW
local openGoalEdit = view.openGoalEdit
local resetTooltip = view.resetTooltip
local runDeltaClass = view.runDeltaClass
local runDeltaSlotW = view.runDeltaSlotW
local runTimeClass = view.runTimeClass
local runTimeSlotW = view.runTimeSlotW
local shouldShowInstances = view.shouldShowInstances
local showGphTooltip = view.showGphTooltip
local showLockoutTooltip = view.showLockoutTooltip
local showNewSessionTooltip = view.showNewSessionTooltip
local showPlayTip = view.showPlayTip
local showRunTooltip = view.showRunTooltip
local showTip = view.showTip
local startRootDrag = view.startRootDrag
local stopRootDrag = view.stopRootDrag
local styleResetButton = view.styleResetButton
local totalText = view.totalText
local updatePips = view.updatePips
local wireTip = view.wireTip

local lootExpanded = false
local lootOffset = 0
local lootHeld, lootSeen = false, 0 -- keep a scrolled list in place, and the last drop it has drawn
local lootLastRow = nil -- the last visible row, which a drop from further down can borrow
local lootWheel = false -- drawing for the mouse wheel: rows move under the mouse on purpose
local LOOT_MAX_EXPANDED = 8
local NO_ITEMS = {}
local FRESH_SECONDS = 5
local freshDrops, freshTimer = {}, false -- entry -> { qty, untilAt }: what just dropped, lit up for a moment
-- One row per item: the most valuable first, or the newest.
local function lootItems()
    if ns.db.hud.lootSort == "latest" then return ns.Tracker.GetLatestItems() end
    return ns.Tracker.GetSortedItems()
end

local function lootListShown()
    local cfg = ns.db and ns.db.hud
    return view.compact and cfg and cfg.shown and cfg.mode ~= "micro" and cfg.showLootTicker and true or false
end

local function rowHovered(row)
    return row ~= nil and row:IsShown() and row:IsMouseOver()
end

-- While the mouse holds the last row, a fresh drop further down can't light up there. It waits until the mouse leaves.
local function keepWaitingDrops(now)
    local f, n = view.compact, 0
    if lootOffset > 0 or ns.db.hud.lootSort == "latest" or not lootListShown() then return end
    while f.lootRows[n + 1] and f.lootRows[n + 1]:IsShown() do n = n + 1 end
    if n == 0 then return end
    local listed = ns.db.session and ns.db.session.items or NO_ITEMS
    for entry, d in pairs(freshDrops) do
        local waits = listed[entry.key] == entry and (entry.count or 0) > 0
        for i = 1, n do
            if f.lootRows[i]._item == entry then waits = false end
        end
        if waits then d.untilAt = now + FRESH_SECONDS end
    end
end

local function pruneFresh()
    freshTimer = false
    local now, nextAt = ns.Now(), nil
    if lootLastRow and rowHovered(lootLastRow) then keepWaitingDrops(now) end
    for entry, d in pairs(freshDrops) do
        if d.untilAt <= now then
            freshDrops[entry] = nil
        elseif not nextAt or d.untilAt < nextAt then
            nextAt = d.untilAt
        end
    end
    if nextAt then
        freshTimer = true
        C_Timer.After(math.min(FRESH_SECONDS, math.max(1, nextAt - now)), pruneFresh)
    end
    HUD.Refresh()
end

local function markFresh(entry, qty)
    if not lootListShown() or not (C_Timer and type(C_Timer.After) == "function") then return end
    local d, now = freshDrops[entry], ns.Now()
    if not d then
        d = { qty = 0, untilAt = 0 }
        freshDrops[entry] = d
    end
    if d.untilAt <= now then d.qty = 0 end
    d.qty, d.untilAt = d.qty + qty, now + FRESH_SECONDS
    if not freshTimer then
        freshTimer = true
        C_Timer.After(FRESH_SECONDS, pruneFresh)
    end
end

local function freshQty(entry, now)
    local d = freshDrops[entry]
    return d and d.untilAt > now and d.qty or nil
end

-- A warm shimmer that fades out over what is left of the moment, also when the item changes its row.
local function shimmer(row, entry, now)
    local d = freshDrops[entry]
    if not row.fade or (row._glowItem == entry and row._glowUntil == d.untilAt) then return end
    row._glowItem, row._glowUntil = entry, d.untilAt
    local left = math.min(FRESH_SECONDS, d.untilAt - now)
    row.fade:Stop()
    row.fade.step:SetFromAlpha(left / FRESH_SECONDS)
    row.fade.step:SetDuration(left)
    row.fade:Play()
end

-- Sorted by value, a drop further down would go unnoticed. The best one takes the last row for a moment, unless
-- that row's own item just dropped and is worth more. With the newest first, fresh drops are on top anyway.
-- Under the mouse the last row keeps what it shows, until the wheel moves the list.
local function lastRowItem(items, last, row, now)
    if lootOffset > 0 or lootWheel then return nil end
    if rowHovered(row) then
        for i = last + 1, #items do
            if items[i] == row._item then return items[i] end
        end
        return nil
    end
    if ns.db.hud.lootSort == "latest" or not next(freshDrops) then return nil end
    local best, bestValue
    for i = last, #items do
        local qty = freshQty(items[i], now)
        local value = qty and qty * (items[i].unitValue or 0)
        if value and (not best or value > bestValue) then best, bestValue = i, value end
    end
    return best and best > last and items[best] or nil
end

-- A scrolled list stays where it is while things move around. What just dropped or got a new price moves itself,
-- so the first visible row that didn't is the one to hold on to.
local function holdScroll(items, rows)
    for j = 1, #rows do
        local it = rows[j]._item
        if not it then return end
        if (it.lastSerial or 0) <= lootSeen and (it.totalValue or 0) == rows[j]._cVal then
            for k = 1, #items do
                if items[k] == it then
                    lootOffset = k - j
                    return
                end
            end
        end
    end
end

function view.buildCompact(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetWidth(TILE_W)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.sheen = UI.AddSheen(f, 38)
    f.border = UI.Border(f, C.edge, 0.60)

    -- Header bar (38px: the horse, HIVE FARM, borderless ghost controls)
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    f.head:SetHeight(38)
    f.headBg = f.head:CreateTexture(nil, "BACKGROUND")
    f.headBg:SetAllPoints(f.head)
    UI.SetColor(f.headBg, C.void, 0.72)
    f.headRule = f.head:CreateTexture(nil, "ARTWORK")
    f.headRule:SetPoint("BOTTOMLEFT", 10, 0)
    f.headRule:SetPoint("BOTTOMRIGHT", -10, 0)
    f.headRule:SetHeight(1)
    UI.SetColor(f.headRule, C.edge, 0.45)

    f.icon = UI.Unsnap(f.head:CreateTexture(nil, "ARTWORK"))
    f.icon:SetPoint("LEFT", f.head, "LEFT", 10, 0)

    f.title = UI.Unsnap(f.head:CreateTexture(nil, "ARTWORK"))
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)

    f.sub = UI.Text(f.head, 17, C.gold, "title")
    f.sub:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
    f.sub:SetText(L.ADDON_SUB)

    f.lockIco = UI.Unsnap(f.head:CreateTexture(nil, "ARTWORK"))
    f.lockIco:SetSize(12, 12)
    f.lockIco:SetPoint("LEFT", f.sub, "RIGHT", 6, 0)
    ns.Media.SetIcon(f.lockIco, "lock")
    f.lockIco:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.65)
    f.lockIco:Hide()

    -- 3 sleek borderless ghost buttons: [Compact Bar], [Gear Settings], [× Hide]
    f.closeBtn = UI.IconButton(f.head, 24, "close", C.text3, C.emberRim, function()
        HUD.SetShown(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", f.head, "RIGHT", -8, 0)
    wireTip(f.closeBtn, ns.TITLE, L.TIP_HIDE_HUD)

    f.winBtn = UI.IconButton(f.head, 24, "gear", C.text2, C.white, function()
        if ns.Window then ns.Window.Toggle() end
    end, true)
    f.winBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -2, 0)
    wireTip(f.winBtn, ns.TITLE, L.TIP_OPEN_WINDOW)

    f.swapBtn = UI.IconButton(f.head, 24, "collapse", C.text2, C.white, function()
        HUD.SwapMode()
    end, true)
    f.swapBtn:SetPoint("RIGHT", f.winBtn, "LEFT", -2, 0)
    wireTip(f.swapBtn, L.MODE_MICRO, L.TIP_SWAP_TO_MICRO)

    -- Open, calm GPH & Session area (soft obsidian wash, subtle bottom hairline — no nested box)
    f.gphBlock = CreateFrame("Frame", nil, f)
    f.gphBlock:SetWidth(TILE_W - 2)
    f.gphBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -39)
    f.gphBlock:EnableMouse(true)
    f.gphBlock:RegisterForDrag("LeftButton")
    f.gphBlock:SetScript("OnDragStart", startRootDrag)
    f.gphBlock:SetScript("OnDragStop", stopRootDrag)
    f.gphBlock:SetScript("OnEnter", showGphTooltip)
    f.gphBlock:SetScript("OnLeave", hideTip)
    f.gphBg = f.gphBlock:CreateTexture(nil, "BACKGROUND")
    f.gphBg:SetAllPoints(f.gphBlock)
    UI.SetColor(f.gphBg, C.void, 0.62)
    f.gphBotLine = f.gphBlock:CreateTexture(nil, "ARTWORK")
    f.gphBotLine:SetPoint("BOTTOMLEFT", 0, 0)
    f.gphBotLine:SetPoint("BOTTOMRIGHT", 0, 0)
    f.gphBotLine:SetHeight(1)
    UI.SetColor(f.gphBotLine, C.edge, 0.38)

    f.dot = f.gphBlock:CreateTexture(nil, "ARTWORK")
    f.dot:SetSize(6, 6)
    f.dot:SetPoint("TOPLEFT", 11, -10)
    UI.SetColor(f.dot, C.edge2, 1)
    f.dotKey = f.gphBlock:CreateTexture(nil, "BORDER")
    f.dotKey:SetPoint("TOPLEFT", f.dot, "TOPLEFT", -1, 1)
    f.dotKey:SetPoint("BOTTOMRIGHT", f.dot, "BOTTOMRIGHT", 1, -1)
    f.dotKey:SetColorTexture(0, 0, 0, 0.85)

    f.clock = UI.Text(f.gphBlock, 12, C.text2, "num")
    f.clock:SetPoint("LEFT", f.dot, "RIGHT", 7, 0)

    f.bagWarn = UI.Text(f.gphBlock, 12, C.amber, "strong")
    f.bagWarn:SetPoint("RIGHT", f.gphBlock, "TOPRIGHT", -11, -13)
    f.received = UI.Text(f.gphBlock, 12, C.okText, "num")
    f.received:SetPoint("RIGHT", f.gphBlock, "TOPRIGHT", -11, -13)
    f.bagIco = UI.Unsnap(f.gphBlock:CreateTexture(nil, "ARTWORK"))
    f.bagIco:SetSize(12, 12)
    f.bagIco:SetPoint("RIGHT", f.bagWarn, "LEFT", -4, 0)
    ns.Media.SetIcon(f.bagIco, "bag")

    f.gph = UI.Text(f.gphBlock, 24, C.gold, "num")
    f.gph:SetPoint("TOPLEFT", 11, -24)
    f.gphUnit = UI.Text(f.gphBlock, 13, C.text3, "body")
    f.gphUnit:SetPoint("BOTTOMLEFT", f.gph, "BOTTOMRIGHT", 2, 3)
    f.gphUnit:SetText(L.GPH_SUFFIX)

    f.totalVal = UI.Text(f.gphBlock, 16, C.text, "num")
    f.totalVal:SetPoint("TOPRIGHT", -11, -26)
    f.totalLbl = UI.Hint(f.gphBlock, 13, C.text3)
    f.totalLbl:SetPoint("TOPRIGHT", f.totalVal, "BOTTOMRIGHT", 0, -2)

    -- The start prompt shares the row, but not the narrower type used for amounts.
    f.readyHint = UI.Hint(f.gphBlock, 14, C.text2)
    f.readyHint:SetPoint("TOPLEFT", 11, -64)
    f.readyHint:SetWidth(TILE_W - 24)
    f.readyHint:SetJustifyH("LEFT")
    f.readyHint:SetWordWrap(false)

    -- Keep split labels on SemiBold + pixel rounding so thin Inter-Regular stems (l/n before d)
    -- never open false word gaps in WoW's glyph atlas ("Gol d" / "Ven dor").
    f.splitLbl1 = UI.Hint(f.gphBlock, 13, C.text3)
    f.splitLbl1:SetPoint("TOPLEFT", 11, -65)
    f.splitVal1 = UI.Text(f.gphBlock, 13, C.goldCoin, "num")
    f.splitVal1:SetRoundLayoutToNearestPixel(true)
    f.splitVal1:SetPoint("LEFT", f.splitLbl1, "RIGHT", 4, 0)
    f.splitDot = UI.Hint(f.gphBlock, 12, C.edge2)
    f.splitDot:SetPoint("LEFT", f.splitVal1, "RIGHT", 5, 0)
    f.splitDot:SetText("·")
    f.splitLbl2 = UI.Hint(f.gphBlock, 13, C.text3)
    f.splitLbl2:SetPoint("LEFT", f.splitDot, "RIGHT", 5, 0)
    f.splitVal2 = UI.Text(f.gphBlock, 13, C.text, "num")
    f.splitVal2:SetRoundLayoutToNearestPixel(true)
    f.splitVal2:SetPoint("LEFT", f.splitLbl2, "RIGHT", 4, 0)

    -- Inline clickable Gold Goal row + borderless 4px progress track inside GPH well
    f.goalRow = CreateFrame("Button", nil, f.gphBlock)
    f.goalRow:SetSize(TILE_W - 24, 24)
    if f.goalRow.RegisterForClicks then f.goalRow:RegisterForClicks("LeftButtonUp") end
    f.goalRow:RegisterForDrag("LeftButton")
    f.goalRow:SetScript("OnDragStart", startRootDrag)
    f.goalRow:SetScript("OnDragStop", stopRootDrag)
    f.goalRow:Hide()
    f.goalHl = f.goalRow:CreateTexture(nil, "BACKGROUND")
    f.goalHl:SetPoint("TOPLEFT", -3, 2)
    f.goalHl:SetPoint("BOTTOMRIGHT", 3, -1)
    UI.SetColor(f.goalHl, C.stone3, 0)
    f.goalIco = UI.Unsnap(f.goalRow:CreateTexture(nil, "ARTWORK"))
    f.goalIco:SetSize(12, 12)
    f.goalIco:SetPoint("TOPLEFT", 0, -1)
    ns.Media.SetIcon(f.goalIco, "target")
    f.goalIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    f.goalTxt = UI.Text(f.goalRow, 12, C.gold, "num")
    f.goalTxt:SetPoint("LEFT", f.goalIco, "RIGHT", 5, 0)
    f.goalTargetFs = UI.Text(f.goalRow, 12, C.text3, "body")
    f.goalTargetFs:SetPoint("LEFT", f.goalTxt, "RIGHT", 4, 0)
    f.goalPct = UI.Text(f.goalRow, 12, C.text3, "num")
    f.goalPct:SetPoint("RIGHT", f.goalRow, "TOPRIGHT", 0, -7)
    f.goalEdit = createGoalEditBox(f.goalRow, 86, 17, function()
        f.goalTxt:Show()
        f.goalTargetFs:Show()
        f.goalPct:Show()
    end)
    f.goalEdit:SetPoint("LEFT", f.goalIco, "RIGHT", 4, 0)
    if f.goalEdit.SetFrameLevel and f.goalRow.GetFrameLevel then
        f.goalEdit:SetFrameLevel((f.goalRow:GetFrameLevel() or 1) + 5)
    end
    f.goalRow:SetScript("OnEnter", function(self)
        UI.SetColor(f.goalHl, C.stone3, 0.42)
        showGphTooltip(self)
    end)
    f.goalRow:SetScript("OnLeave", function()
        UI.SetColor(f.goalHl, C.stone3, 0)
        hideTip()
    end)
    f.goalRow:SetScript("OnClick", function()
        hideTip()
        openGoalEdit(f.goalEdit, function()
            f.goalTxt:Hide()
            f.goalTargetFs:Hide()
            f.goalPct:Hide()
        end)
    end)
    f.goalTrack = CreateFrame("Frame", nil, f.goalRow)
    f.goalTrack:SetPoint("BOTTOMLEFT", 0, 0)
    f.goalTrack:SetPoint("BOTTOMRIGHT", 0, 0)
    f.goalTrack:SetHeight(4)
    local gtBg = f.goalTrack:CreateTexture(nil, "BACKGROUND")
    gtBg:SetAllPoints(f.goalTrack)
    UI.SetColor(gtBg, C.stone2, 0.95)
    f.goalFill = f.goalTrack:CreateTexture(nil, "ARTWORK")
    f.goalFill:SetPoint("TOPLEFT", 0, 0)
    f.goalFill:SetPoint("BOTTOMLEFT", 0, 0)
    f.goalFill:SetWidth(1)
    UI.SetColor(f.goalFill, C.gold, 0.95)

    -- Calm action row: [Start / Pause] + [Neu / Reset]
    f.ctrlBlock = CreateFrame("Frame", nil, f)
    f.ctrlBlock:SetSize(TILE_W - 20, 28)

    f.playBtn = UI.ActionButton(f.ctrlBlock, 170, 28, "play", L.BTN_START, "stone", function()
        view.confirmResetUntil = 0
        ns.Tracker.TogglePause()
    end)
    f.playBtn:SetPoint("LEFT", 0, 0)
    f.playBtn:HookScript("OnEnter", showPlayTip)
    f.playBtn:HookScript("OnLeave", hideTip)

    f.newBtn = UI.ActionButton(f.ctrlBlock, 90, 28, "plus", L.BTN_NEW_SHORT, "stone", handleNewSessionClick)
    f.newBtn:SetPoint("RIGHT", 0, 0)
    f.newBtn:HookScript("OnEnter", showNewSessionTooltip)
    f.newBtn:HookScript("OnLeave", hideTip)

    -- Shared 26px context bag-action slot (Drop Junk > Disenchant > Open Container; never 2 buttons at once)
    f.deSlot = CreateFrame("Frame", nil, f)
    f.deSlot:SetSize(TILE_W - 20, 26)
    f.deSlot:Hide()

    f.junkBtn = UI.ActionButton(f.deSlot, TILE_W - 20, 26, "clear", "", "stone", clickJunk)
    f.junkBtn:HookScript("OnHide", clearJunk)
    f.junkBtn:SetPoint("TOPLEFT", f.deSlot, "TOPLEFT", 0, 0)
    f.junkBtn:HookScript("OnEnter", function(self)
        if ns.BagActions and ns.BagActions.ShowJunkTooltip then
            ns.BagActions.ShowJunkTooltip(self)
        end
    end)
    f.junkBtn:HookScript("OnLeave", hideTip)
    f.junkBtn:Hide()

    -- Instance Run Timer & PB row (4 separate FontStrings + trophy icon -> 0 jitter, 0 green bug, +38px DE room)
    f.runBlock = CreateFrame("Frame", nil, f)
    f.runBlock:SetWidth(TILE_W - 20)
    f.runBlock:EnableMouse(true)
    f.runBlock:RegisterForDrag("LeftButton")
    f.runBlock:SetScript("OnDragStart", startRootDrag)
    f.runBlock:SetScript("OnDragStop", stopRootDrag)
    f.runBlock:SetScript("OnEnter", showRunTooltip)
    f.runBlock:SetScript("OnLeave", hideTip)
    f.runLine = f.runBlock:CreateTexture(nil, "ARTWORK")
    f.runLine:SetPoint("TOPLEFT", 0, 0)
    f.runLine:SetPoint("TOPRIGHT", 0, 0)
    f.runLine:SetHeight(1)
    UI.SetColor(f.runLine, C.edge, 0.50)
    -- Separate Blizzard-icon vs addon-TRILINEAR texture objects so neither ever switches filter mode
    f.runZoneIco = UI.Unsnap(f.runBlock:CreateTexture(nil, "ARTWORK"))
    f.runZoneIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.runZoneIco:SetPoint("LEFT", f.runBlock, "LEFT", 2, -1)
    f.runZoneIco:Hide()
    f.runIcoKey = f.runBlock:CreateTexture(nil, "BORDER")
    f.runIcoKey:SetPoint("TOPLEFT", f.runZoneIco, "TOPLEFT", -1, 1)
    f.runIcoKey:SetPoint("BOTTOMRIGHT", f.runZoneIco, "BOTTOMRIGHT", 1, -1)
    f.runIcoKey:SetColorTexture(0, 0, 0, 0.9)
    f.runIcoKey:Hide()

    f.runVecIco = UI.Unsnap(f.runBlock:CreateTexture(nil, "ARTWORK"))
    f.runVecIco:SetSize(12, 12)
    f.runVecIco:SetPoint("LEFT", f.runBlock, "LEFT", 2, -1)
    ns.Media.SetIcon(f.runVecIco, "dungeon")
    f.runVecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    f.runIco = f.runVecIco

    f.runTime = UI.Text(f.runBlock, 12, C.text, "num")
    f.runTime:SetPoint("LEFT", f.runIco, "RIGHT", 6, 0)
    f.runTime:SetJustifyH("LEFT")
    f.runTime:SetWordWrap(false)

    f.runZone = UI.Text(f.runBlock, 12, C.text2, "body")
    f.runZone:SetPoint("LEFT", f.runIco, "RIGHT", 51, 0)
    f.runZone:SetWidth(112)
    f.runZone:SetJustifyH("LEFT")
    f.runZone:SetWordWrap(false)

    f.runDelta = UI.Text(f.runBlock, 12, C.okText, "num")
    f.runDelta:SetPoint("RIGHT", f.runBlock, "RIGHT", -2, -1)
    f.runDelta:SetJustifyH("RIGHT")
    f.runDelta:SetWordWrap(false)

    f.runPb = UI.Text(f.runBlock, 12, C.text3, "num")
    f.runPb:SetPoint("RIGHT", f.runBlock, "RIGHT", -46, -1)
    f.runPb:SetJustifyH("RIGHT")
    f.runPb:SetWordWrap(false)

    f.runPbIco = UI.Unsnap(f.runBlock:CreateTexture(nil, "ARTWORK"))
    f.runPbIco:SetSize(12, 12)
    f.runPbIco:SetPoint("RIGHT", f.runPb, "LEFT", -4, 0)
    ns.Media.SetIcon(f.runPbIco, "trophy")
    f.runPbIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.82)

    -- Hidden live glyph-width probe (same font/scale as f.runTime, never shown visually)
    f.runMeasure = UI.Text(f.runBlock, 12, C.text, "num")
    f.runMeasure:SetPoint("TOPLEFT", f.runBlock, "TOPLEFT", 0, 0)
    f.runMeasure:SetWordWrap(false)
    f.runMeasure:SetAlpha(0)
    f._runSlotCache = {}

    -- Smart Instance Lockouts + calm icon Reset button + Lockout-Pip tooltip hit area
    f.lockBlock = CreateFrame("Frame", nil, f)
    f.lockBlock:SetWidth(TILE_W - 20)
    f.lockLine = f.lockBlock:CreateTexture(nil, "ARTWORK")
    f.lockLine:SetPoint("TOPLEFT", 0, 0)
    f.lockLine:SetPoint("TOPRIGHT", 0, 0)
    f.lockLine:SetHeight(1)
    UI.SetColor(f.lockLine, C.edge, 0.50)

    f.lockTipHit = CreateFrame("Frame", nil, f.lockBlock)
    f.lockTipHit:SetPoint("TOPLEFT", 0, -4)
    f.lockTipHit:SetSize(162, 28)
    f.lockTipHit:EnableMouse(true)
    f.lockTipHit:RegisterForDrag("LeftButton")
    f.lockTipHit:SetScript("OnDragStart", startRootDrag)
    f.lockTipHit:SetScript("OnDragStop", stopRootDrag)
    f.lockTipHit:SetScript("OnEnter", showLockoutTooltip)
    f.lockTipHit:SetScript("OnLeave", hideTip)

    -- One line: the count, its five marks, Reset. At the limit the wait takes the marks' place.
    f.lockCountFs = UI.Text(f.lockBlock, 12, C.text2, "num")
    f.lockCountFs:SetPoint("LEFT", f.lockBlock, "TOPLEFT", 2, -18)
    f.lockMeta = UI.Text(f.lockBlock, 12, C.text3, "body")
    f.lockMeta:SetPoint("LEFT", f.lockBlock, "TOPLEFT", 32, -18)
    f.lockMeta:SetWidth(132)
    f.lockMeta:SetJustifyH("LEFT")
    f.lockMeta:SetWordWrap(false)

    f.pips = {}
    for i = 1, CAP do
        f.pips[i] = makePipTrack(f.lockBlock, 20, 7, 0.55, "LEFT", f.lockBlock, "TOPLEFT", 32 + (i - 1) * 24, -18)
    end

    f.resetBtn = UI.ActionButton(f.lockBlock, 90, 24, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    f.resetBtn:SetPoint("TOPRIGHT", 0, -6)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)

    -- Optional Loot Ticker (fixed collapsed height, mouse-wheel scrollable + 1-click More/Less expand)
    f.lootBlock = CreateFrame("Frame", nil, f)
    f.lootBlock:SetWidth(TILE_W - 20)
    f.lootBlock:EnableMouse(true)
    f.lootBlock:RegisterForDrag("LeftButton")
    f.lootBlock:SetScript("OnDragStart", startRootDrag)
    f.lootBlock:SetScript("OnDragStop", stopRootDrag)
    if f.lootBlock.EnableMouseWheel then f.lootBlock:EnableMouseWheel(true) end
    f.lootBlock:SetScript("OnMouseWheel", function(_, delta)
        if not ns.db then return end
        local total = #lootItems()
        if total == 0 then return end
        local cfg = ns.db and ns.db.hud
        local baseRows = math.max(1, math.min((cfg and cfg.lootLines) or 3, 5))
        local maxRows = lootExpanded and LOOT_MAX_EXPANDED or baseRows
        local maxOff = math.max(0, total - maxRows)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, lootOffset + step))
        if nextOff ~= lootOffset then
            lootOffset, lootHeld, lootWheel = nextOff, false, true
            HUD.Refresh()
            lootWheel = false
        end
    end)
    f.lootLine = f.lootBlock:CreateTexture(nil, "ARTWORK")
    f.lootLine:SetPoint("TOPLEFT", 0, 0)
    f.lootLine:SetPoint("TOPRIGHT", 0, 0)
    f.lootLine:SetHeight(1)
    UI.SetColor(f.lootLine, C.edge, 0.50)

    f.lootTitle = UI.Text(f.lootBlock, 12, C.text2, "strong")
    f.lootTitle:SetPoint("LEFT", f.lootBlock, "TOPLEFT", 2, -15) -- the middle of the header line, as for the sum on the right
    f.lootTitle:SetText(L.SEC_LOOT)

    f.lootEmpty = UI.Hint(f.lootBlock)
    f.lootEmpty:SetJustifyH("CENTER")
    f.lootEmpty:SetText(L.HUD_LOOT_EMPTY or "No drops yet")
    f.lootEmpty:Hide()

    -- Built lazily when showLootTicker is first enabled (keeps login frame count lean while preserving f.lootRows table)
    f.lootRows = {}

    return f
end

local function ensureLootRows(f)
    if not f or #f.lootRows > 0 then return end
    local L = ns.L
    for i = 1, LOOT_MAX_EXPANDED do
        local r = CreateFrame("Frame", nil, f.lootBlock)
        r:SetSize(TILE_W - 20, 20)
        r:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 22)
        r:EnableMouse(true)
        r:SetMouseClickEnabled(not view.lastMousePass)
        r:RegisterForDrag("LeftButton")
        r:SetScript("OnDragStart", startRootDrag)
        r:SetScript("OnDragStop", stopRootDrag)
        r.glow = r:CreateTexture(nil, "BACKGROUND", nil, -1)
        r.glow:SetAllPoints(r)
        UI.SetColor(r.glow, C.gold, 0.08)
        r.glow:Hide()
        if r.glow.CreateAnimationGroup then
            r.fade = r.glow:CreateAnimationGroup()
            r.fade:SetToFinalAlpha(true)
            r.fade.step = r.fade:CreateAnimation("Alpha")
            r.fade.step:SetToAlpha(0)
        end
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone3, 0)
        r:SetScript("OnEnter", function(self)
            UI.SetColor(self.hl, C.stone3, 0.48)
            ns.LootTip.Show(self, self._item)
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone3, 0)
            ns.LootTip.Hide(self)
            if self == lootLastRow and (f._lootPinned or next(freshDrops)) then
                keepWaitingDrops(ns.Now())
                HUD.Refresh()
            end
        end)
        r:SetScript("OnHide", function(self) ns.LootTip.Hide(self) end)
        r:SetScript("OnMouseDown", function(self, btn)
            if btn == "RightButton" then
                self._pressedKey = self._item and self._item.key
                self._pressedSession = ns.db and ns.db.session
            end
        end)
        r:SetScript("OnMouseUp", function(self, btn)
            if btn ~= "RightButton" then return end
            local pKey, pSess = self._pressedKey, self._pressedSession
            self._pressedKey, self._pressedSession = nil, nil
            if self.IsMouseOver and not self:IsMouseOver() then return end
            if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
            local it = self._item
            local s = ns.db and ns.db.session
            if not it or not s or s ~= pSess or it.key ~= pKey then return end
            local entry = s.items and s.items[it.key]
            if not entry or not ns.ItemRules then return end
            ns.LootTip.Hide()
            ns.ItemRules.ShowPopover(self, {
                id = entry.id,
                key = entry.key,
                link = entry.link,
                name = entry.name,
                quality = entry.quality,
                icon = entry.icon,
                vendorPrice = entry.vendorPrice,
                ambiguousVariant = entry.ambiguousVariant,
                entry = entry,
                session = s,
            }, true)
        end)
        r.icon = UI.ItemIcon(r, 16)
        r.icon:SetPoint("LEFT", 1, 0)
        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 7, 0)
        r.name:SetWidth(176)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.val = UI.Text(r, 12, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", -1, 0)
        r.qty = UI.Text(r, 12, C.text3, "num")
        -- The count belongs to the item, as in WoW's own loot messages. The value on the right is for all of them.
        r.qty:SetPoint("LEFT", r.name, "RIGHT", 5, 0)
        r.qty:Hide()
        r.add = UI.Text(r, 12, C.text, "num")
        r.add:Hide()
        if view.lastFrameless then
            UI.SetFloatingLegibility(r.add, true, 12, "num")
            UI.SetFloatingLegibility(r.name, true, 12, "body")
            UI.SetFloatingLegibility(r.qty, true, 12, "num")
            UI.SetFloatingLegibility(r.val, true, 12, "num")
        end
        r:Hide()
        f.lootRows[i] = r
    end

    -- Quiet inline header expand toggle (shown only when more drops exist than base rows; zero height shift)
    f.lootFoot = CreateFrame("Frame", nil, f.lootBlock)
    f.lootFoot:SetSize(84, 18)
    f.lootFoot:SetPoint("TOPRIGHT", f.lootBlock, "TOPRIGHT", 0, -6)
    f.lootFoot:Hide()

    -- Even the long list can leave items out. Then a last line adds them up.
    f.lootRestLbl = UI.Text(f.lootBlock, 12, C.text3, "body")
    f.lootRestLbl:SetPoint("LEFT", f.lootBlock, "TOPLEFT", 24, -26 - LOOT_MAX_EXPANDED * 22 - 9)
    f.lootRestVal = UI.Text(f.lootBlock, 12, C.goldCoin, "num")
    f.lootRestVal:SetPoint("RIGHT", f.lootBlock, "TOPRIGHT", -1, -26 - LOOT_MAX_EXPANDED * 22 - 9)
    if view.lastFrameless then
        UI.SetFloatingLegibility(f.lootRestLbl, true, 12, "body")
        UI.SetFloatingLegibility(f.lootRestVal, true, 12, "num")
    end

    -- The order of the list, right where it is read. A click switches it.
    local sortBtn = CreateFrame("Button", nil, f.lootBlock)
    sortBtn:SetSize(24, 18)
    sortBtn:SetPoint("LEFT", f.lootTitle, "RIGHT", 1, 0)
    sortBtn.ico = UI.Unsnap(sortBtn:CreateTexture(nil, "ARTWORK"))
    sortBtn.ico:SetSize(14, 14)
    sortBtn.ico:SetPoint("CENTER", 0, 0)
    sortBtn.tint = view.lastFrameless and FRAMELESS_META_COL or C.text3
    sortBtn.ico:SetVertexColor(sortBtn.tint[1], sortBtn.tint[2], sortBtn.tint[3], 1)
    local function sortTip(self)
        local latest = ns.db.hud.lootSort == "latest"
        showTip(self, latest and L.LOOT_BY_LATEST or L.LOOT_BY_VALUE,
            latest and L.LOOT_SORT_TO_VALUE or L.LOOT_SORT_TO_LATEST, C.gold)
    end
    sortBtn:SetScript("OnEnter", function(self)
        self.ico:SetVertexColor(C.white[1], C.white[2], C.white[3], 1)
        sortTip(self)
    end)
    sortBtn:SetScript("OnLeave", function(self)
        self.ico:SetVertexColor(self.tint[1], self.tint[2], self.tint[3], 1)
        hideTip()
    end)
    sortBtn:SetScript("OnClick", function(self)
        ns.db.hud.lootSort = ns.db.hud.lootSort == "latest" and "value" or "latest"
        ns.Emit("HUD_CHANGED")
        sortTip(self)
    end)
    f.lootSortBtn = sortBtn

    local expBtn = CreateFrame("Button", nil, f.lootFoot)
    expBtn:SetAllPoints(f.lootFoot)
    expBtn.ico = UI.Unsnap(expBtn:CreateTexture(nil, "ARTWORK"))
    expBtn.ico:SetSize(12, 12)
    expBtn.ico:SetPoint("RIGHT", expBtn, "RIGHT", -2, 0)
    ns.Media.SetIcon(expBtn.ico, "chevron-down")
    expBtn.ico:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.90)
    expBtn.lbl = UI.Text(expBtn, 12, C.text2, "strong")
    expBtn.lbl:SetPoint("RIGHT", expBtn.ico, "LEFT", -3, 0)
    expBtn.lbl:SetJustifyH("RIGHT")
    if view.lastFrameless then
        UI.SetFloatingLegibility(expBtn.lbl, true, 12, "strong")
    end
    expBtn:SetScript("OnEnter", function(self)
        self.lbl:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        self.ico:SetVertexColor(C.white[1], C.white[2], C.white[3], 1)
        showTip(self, lootExpanded and (L.LOOT_LESS or "Less") or (L.LOOT_MORE or "More"),
            lootExpanded and L.LOOT_TIP_COLLAPSE or L.LOOT_TIP_EXPAND, C.gold)
    end)
    expBtn:SetScript("OnLeave", function(self)
        self.lbl:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        self.ico:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.90)
        hideTip()
    end)
    expBtn:SetScript("OnClick", function()
        lootExpanded = not lootExpanded
        if not lootExpanded then lootOffset, lootHeld = 0, false end
        HUD.Refresh()
    end)
    f.lootExpandBtn = expBtn
end

local function styleCompactButtons(f, stats, confirming, frameless)
    local L = ns.L
    if stats.running then
        f.playBtn:SetAction("pause", L.BTN_PAUSE)
        f.playBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.gold, C.text, C.gold, 0.65)
    else
        f.playBtn:SetAction("play", (stats.hasData or stats.autoPauseReason) and L.BTN_RESUME or L.BTN_START)
        f.playBtn:SetPalette(C.okBg, PLAY_HOVER_OK, C.ok, C.okText, frameless and C.okText or C.white, C.okText, 0.75)
    end
    f.playBtn:SetFrameless(frameless)

    if confirming then
        f.newBtn:SetSoftDisabled(false)
        f.newBtn:SetAction("plus", L.BTN_CONFIRM)
        f.newBtn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        f.newBtn:SetFrameless(false)
    else
        f.newBtn:SetAction("plus", L.BTN_NEW_SHORT)
        f.newBtn:SetPalette(C.stone2, C.stone3, C.edge, C.edge2, C.text2, C.text3, 0.65)
        f.newBtn:SetSoftDisabled(not stats.hasData)
        f.newBtn:SetFrameless(frameless)
    end
end

local function setSplitValue(fs, copper, whole, idleCol)
    local text = UI.PartText(copper, whole)
    -- Near break-even, two large amounts may differ by only a few copper.
    local tight = whole == "coins" and #text >= 11
    ns.Media.SetFont(fs, tight and 12 or 13, "num")
    if tight then text = text:gsub(" ", "") end
    fs:SetText(text)
    local c = copper ~= 0 and UI.MoneyColorNum(copper, false) or idleCol
    fs:SetTextColor(c[1], c[2], c[3], 1)
end

-- ---------------------------------------------------------------------------
-- Layout routines (100% non-secure frames -> safe in combat too)
-- ---------------------------------------------------------------------------
function view.layoutCompact(f, stats, run, lockCount, nextFreeIn, now)
    local cfg = ns.db.hud
    local L = ns.L
    local fl = cfg.frameless and true or false
    local alpha = fl and 0 or (cfg.bgAlpha or 0.90)
    local locked = cfg.locked and true or false
    local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
    local shownTotal = useNet and stats.net or stats.gross
    local metaCol = fl and FRAMELESS_META_COL or C.text3

    if f._cFl ~= fl or f._cAlpha ~= alpha or f._cLocked ~= locked then
        f._cFl, f._cAlpha, f._cLocked = fl, alpha, locked
        UI.SetColor(f.bg, C.night, alpha)
        f.keyline:SetShown(not fl and alpha >= 0.25)
        f.sheen:SetShown(not fl and alpha >= 0.4)
        f.border:SetShown(not fl)
        UI.SetColor(f.headBg, C.void, fl and 0 or math.min(0.85, alpha * 0.85))
        f.headRule:SetShown(not fl)
        UI.SetColor(f.gphBg, C.void, fl and 0 or math.min(0.68, alpha * 0.68))
        f.gphBotLine:SetShown(not fl)
        f.lockIco:SetShown(locked)
    end

    if stats.running then
        if f._dotState ~= "run" then
            f._dotState = "run"
            UI.SetColor(f.dot, C.ok, 1)
            f.clock:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
        end
        local cStr = UI.TickDuration(stats.elapsed, true)
        if f._clockStr ~= cStr then
            f._clockStr = cStr
            f.clock:SetText(cStr)
        end
    elseif stats.hasData or stats.autoPauseReason then
        if f._dotState ~= "pause" then
            f._dotState = "pause"
            UI.SetColor(f.dot, C.amber, 1)
            f.clock:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        end
        local cStr = UI.TickDuration(stats.elapsed, true) .. " · " .. UI.PauseLabel(stats.autoPauseReason)
        if f._clockStr ~= cStr then
            f._clockStr = cStr
            f.clock:SetText(cStr)
        end
    else
        local rc = fl and C.text2 or C.textDim
        if f._dotState ~= "ready" or f._readyCol ~= rc then
            f._dotState, f._readyCol = "ready", rc
            UI.SetColor(f.dot, C.edge2, 1)
            f.clock:SetTextColor(rc[1], rc[2], rc[3], 1)
        end
        if f._clockStr ~= L.READY then
            f._clockStr = L.READY
            f.clock:SetText(L.READY)
        end
    end

    local y = 39

    -- Calm GPH & Session well (anchored once at buildCompact to y = -39)
    local shownGph = useNet and stats.netGph or stats.gph
    local isLiveOrData = stats.running or stats.hasData
    local gphKey = UI.GphDisplayKey(shownGph)
    local early = stats.elapsed < 60
    local gphStr = early and totalText(shownTotal, stats) or UI.TickGPH(shownGph, gphKey)
    if f._gphStr ~= gphStr then
        f._gphStr = gphStr
        f.gph:SetText(gphStr)
    end
    local estimated = stats.ahEstCopper > 0
    local unitStr = early and "" or L.GPH_SUFFIX .. (estimated and "*" or "")
    if f._unitStr ~= unitStr then
        f._unitStr = unitStr
        f.gphUnit:SetText(unitStr)
    end
    local gphCol, unitCol
    if isLiveOrData then
        local amount = early and shownTotal or shownGph
        gphCol = amount ~= 0 and UI.MoneyColorNum(amount, true) or (fl and C.text2 or C.textDim)
        unitCol = metaCol
    else
        gphCol = fl and C.text2 or C.textDim
        unitCol = gphCol
    end
    if f._gphCol ~= gphCol then
        f._gphCol = gphCol
        f.gph:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
    end
    if f._unitCol ~= unitCol then
        f._unitCol = unitCol
        f.gphUnit:SetTextColor(unitCol[1], unitCol[2], unitCol[3], 1)
    end
    hudCache.shownGph, hudCache.gphKey, hudCache.gphStr, hudCache.gphCol = shownGph, gphKey, gphStr, gphCol

    f.totalVal:SetShown(cfg.showSessionTotal and not early)
    local pendingNote = cfg.showSessionTotal and stats.pendingCount > 0
    f.totalLbl:SetShown(pendingNote)
    if cfg.showSessionTotal then
        local totStr = totalText(shownTotal, stats)
        if f._totStr ~= totStr then
            f._totStr = totStr
            f.totalVal:SetText(totStr)
        end
        local tc = (isLiveOrData and shownTotal ~= 0) and UI.MoneyColorNum(shownTotal, false) or (fl and C.text2 or C.textDim)
        if f._totCol ~= tc then
            f._totCol = tc
            f.totalVal:SetTextColor(tc[1], tc[2], tc[3], 1)
        end
        if pendingNote then
            if f._totLblCol ~= metaCol then
                f._totLblCol = metaCol
                f.totalLbl:SetText(L.PRICE_PENDING)
                f.totalLbl:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
            end
        end
    end

    local lowBags = type(stats.freeBagSlots) == "number" and stats.freeBagSlots <= 6
    f.bagWarn:SetShown(lowBags)
    f.bagIco:SetShown(lowBags)
    if lowBags then
        if f._bagSlots ~= stats.freeBagSlots then
            f._bagSlots = stats.freeBagSlots
            f.bagWarn:SetText(L.BAGS_LOW:format(stats.freeBagSlots))
            local c = stats.freeBagSlots <= 2 and C.emberRim or C.amber
            f.bagWarn:SetTextColor(c[1], c[2], c[3], 1)
            f.bagIco:SetVertexColor(c[1], c[2], c[3], 1)
        end
    end

    -- Reuse the quiet corner opposite the clock. Bag warnings and long
    -- pause labels always win, without changing the height of the HUD.
    local showCash = cfg.showSplit and not lowBags and cfg.showSessionTotal and isLiveOrData
    if showCash then
        f.received:SetText(L.GOLD_RECEIVED .. " " .. ns.FormatGold(stats.receivedCopper, true))
        showCash = measureTextW(f.clock) + measureTextW(f.received) <= TILE_W - 46
    end
    f.received:SetShown(showCash)

    -- The green Start says enough on its own. Only a run timer without a session needs a word.
    local hint = run.active and not run.paused and not isLiveOrData and not stats.autoPauseReason
    local showSplit = cfg.showSplit and isLiveOrData
    f.readyHint:SetShown(hint)
    f.splitLbl1:SetShown(showSplit)
    f.splitVal1:SetShown(showSplit)
    f.splitDot:SetShown(showSplit)
    f.splitLbl2:SetShown(showSplit)
    f.splitVal2:SetShown(showSplit)
    local wellH = pendingNote and 68 or 62
    if hint then
        f.readyHint:SetText(L.HUD_RUN_READY_HINT)
        f.readyHint:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        wellH = 88
    elseif showSplit then
        -- The two parts add up to the value above. Without room for a third number,
        -- repairs and consumables come off the part that is already in the bag.
        local first, second, whole = UI.SplitShown(shownTotal,
            (estimated and stats.confirmed or stats.rawCopper) - stats.deductedCosts)
        f.splitLbl1:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
        f.splitLbl2:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
        local splitDotCol = fl and C.text2 or C.edge2
        f.splitDot:SetTextColor(splitDotCol[1], splitDotCol[2], splitDotCol[3], 1)
        f.splitLbl1:SetText(estimated and L.STATS_SORT_SAFE or L.RAW_GOLD)
        setSplitValue(f.splitVal1, first, whole, metaCol)
        f.splitLbl2:SetText(estimated and L.HUD_EST or L.STATS_TIP_VENDOR_LBL)
        setSplitValue(f.splitVal2, second, whole, metaCol)
        wellH = 88
    end

    local goalGold = tonumber(cfg.goldGoal) or 0
    local showGoal = (goalGold > 0)
    f.goalRow:SetShown(showGoal)
    if showGoal then
        local goalCopper = goalGold * 10000
        local ratio = math.max(0, math.min(1, shownTotal / goalCopper))
        local pct = math.floor(ratio * 100 + 0.5)
        local reached = shownTotal >= goalCopper
        local icoCol = reached and C.okText or C.gold
        local txtCol = reached and C.okText or (shownTotal ~= 0 and UI.MoneyColorNum(shownTotal, true) or metaCol)
        local goalY = -(wellH - 2)
        if f._goalY ~= goalY then
            f._goalY = goalY
            f.goalRow:ClearAllPoints()
            f.goalRow:SetPoint("TOPLEFT", f.gphBlock, "TOPLEFT", 11, goalY)
        end
        f.goalIco:SetVertexColor(icoCol[1], icoCol[2], icoCol[3], 1)
        -- The session value stands right above, unless it is switched off.
        local target = ns.FormatGoal(goalGold)
        f.goalTxt:SetText(cfg.showSessionTotal and target or totalText(shownTotal, stats))
        f.goalTxt:SetTextColor(txtCol[1], txtCol[2], txtCol[3], 1)
        f.goalTargetFs:SetText(cfg.showSessionTotal and "" or "/ " .. target)
        f.goalTargetFs:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
        hudCache.goalPct, hudCache.goalMinutes = pct, ns.GoalMinutes(shownTotal, shownGph)
        f.goalPct:SetText(goalProgress(pct, hudCache.goalMinutes))
        local pc = reached and C.okText or metaCol
        f.goalPct:SetTextColor(pc[1], pc[2], pc[3], 1)
        f.goalTrack:SetShown(not fl)
        local trackInnerW = TILE_W - 24
        local fillW = math.floor(trackInnerW * ratio + 0.5)
        if fillW > 0 then
            f.goalFill:SetWidth(fillW)
            UI.SetColor(f.goalFill, reached and C.ok or C.gold, 0.95)
            f.goalFill:Show()
        else
            f.goalFill:Hide()
        end
        wellH = wellH + 30
    end

    if f._gphH ~= wellH then
        f._gphH = wellH
        f.gphBlock:SetHeight(wellH)
    end
    y = y + wellH + 8

    -- Action row
    if f._yCtrl ~= y then
        f._yCtrl = y
        f.ctrlBlock:ClearAllPoints()
        f.ctrlBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
    end
    styleCompactButtons(f, stats, now < view.confirmResetUntil, fl)
    y = y + 36

    -- Shared 26px context bag action (Prio 1: Drop Junk > Prio 2: Disenchant > Prio 3: Open Container)
    local hudAct = getHudAction(cfg)
    local showAction = (hudAct ~= nil)
    f.deSlot:SetShown(showAction)
    if showAction then
        if f._yDe ~= y then
            f._yDe = y
            f.deSlot:ClearAllPoints()
            f.deSlot:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        end
        y = y + 32
    end

    -- Instance Run Timer & PB row (4 separate FontStrings + 12px trophy icon)
    local last = (cfg.showRunTimer and ns.RunReview.Latest(now)) or nil
    local showRun = cfg.showRunTimer and (run.active or run.pbFlash or last ~= nil)
    hudCache.showRun, hudCache.recap = showRun, last
    hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = nil, nil, nil
    hudCache.runDeltaStr, hudCache.runDeltaSlotW, hudCache.runDeltaClass, hudCache.runDeltaCol = nil, nil, nil, nil
    f.runBlock:SetShown(showRun)
    if showRun then
        if f._yRun ~= y then
            f._yRun = y
            f.runBlock:ClearAllPoints()
            f.runBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
            f.runBlock:SetHeight(30)
        end
        f.runLine:SetShown(not fl)
        if run.active then
            local icoW = applyRunIcon(f, run, run.paused, 12, 18)
            f.runTime:ClearAllPoints()
            f.runTime:SetPoint("LEFT", f.runIco, "RIGHT", 6, 0)
            f.runTime:SetWidth(0)
            f.runTime:SetText(UI.TickDuration(run.elapsed, false))
            local timeSlotW = runTimeSlotW(f, run.elapsed, measureTextW(f.runTime, 40))
            hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = run.elapsed, timeSlotW, runTimeClass(run.elapsed)
            local timeCol = run.paused and C.amber or C.text
            f.runTime:SetTextColor(timeCol[1], timeCol[2], timeCol[3], 1)

            f.runZone:ClearAllPoints()
            f.runZone:SetPoint("LEFT", f.runIco, "RIGHT", 6 + timeSlotW + 5, 0)
            f.runZone:SetText(run.name or "")
            f.runZone:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)

            local rightUsed
            if run.pb then
                local deltaSec = run.delta or 0
                local deltaStr = ns.FormatDelta(deltaSec)
                local dc = run.paused and C.amber or (deltaSec == 0 and C.text2 or (run.pace == "ahead" and C.okText or C.amber))
                f.runDelta:SetText(deltaStr)
                f.runDelta:SetTextColor(dc[1], dc[2], dc[3], 1)
                f.runDelta:Show()
                local deltaSlotW = runDeltaSlotW(f, deltaSec, measureTextW(f.runDelta, 38))
                hudCache.runDeltaStr, hudCache.runDeltaSlotW, hudCache.runDeltaClass, hudCache.runDeltaCol =
                    deltaStr, deltaSlotW, runDeltaClass(deltaSec), dc
                f.runPb:ClearAllPoints()
                f.runPb:SetPoint("RIGHT", f.runBlock, "RIGHT", -(2 + deltaSlotW + 5), -1)
                f.runPb:SetText(ns.FormatDuration(run.pb))
                f.runPb:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
                f.runPb:Show()
                f.runPbIco:Show()
                rightUsed = 2 + deltaSlotW + 5 + measureTextW(f.runPb, 40) + 4 + 12 + 8
            else
                f.runPbIco:Hide()
                f.runPb:Hide()
                f.runDelta:SetText(run.paused and L.PAUSED or L.NO_PB_YET)
                local rc = run.paused and C.amber or metaCol
                f.runDelta:SetTextColor(rc[1], rc[2], rc[3], 1)
                f.runDelta:Show()
                rightUsed = 2 + measureTextW(f.runDelta, 52) + 8
            end
            local leftUsed = 2 + icoW + 6 + timeSlotW + 5
            local availZoneW = (TILE_W - 20) - leftUsed - rightUsed
            if availZoneW >= 24 then
                f.runZone:SetWidth(availZoneW)
                f.runZone:Show()
            else
                f.runZone:Hide()
            end
        elseif last then
            applyRunIcon(f, last, false, 12, 18)
            f.runTime:ClearAllPoints()
            f.runTime:SetPoint("LEFT", f.runIco, "RIGHT", 6, 0)
            f.runTime:SetWidth(0)
            f.runTime:SetText(ns.FormatDuration(last.duration))
            f.runTime:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
            f.runPbIco:Hide()
            f.runPb:Hide()
            f.runDelta:SetText(ns.RunReview.Amount(last))
            local rc = UI.MoneyColor(last.copper, true)
            f.runDelta:SetTextColor(rc[1], rc[2], rc[3], 1)
            f.runDelta:Show()
            f.runZone:ClearAllPoints()
            f.runZone:SetPoint("LEFT", f.runTime, "RIGHT", 8, 0)
            f.runZone:SetWidth(math.max(24, TILE_W - 66 - measureTextW(f.runTime, 44) - measureTextW(f.runDelta, 70)))
            local flash = last.isNewPB and run.pbFlash
            f.runZone:SetText(flash and L.NEW_PB or L.RUN_LAST)
            local zc = flash and C.gold or C.text2
            f.runZone:SetTextColor(zc[1], zc[2], zc[3], 1)
            f.runZone:Show()
        else
            applyRunIcon(f, nil, false, 12, 18)
            f.runTime:ClearAllPoints()
            f.runTime:SetPoint("LEFT", f.runIco, "RIGHT", 6, 0)
            f.runTime:SetWidth(TILE_W - 44)
            f.runTime:SetText(L.NEW_PB)
            f.runTime:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
            f.runZone:Hide()
            f.runPbIco:Hide()
            f.runPb:Hide()
            f.runDelta:Hide()
        end
        y = y + 32
    end

    -- Smart Instance Lockouts + calm icon Reset button
    local showInst = shouldShowInstances(lockCount, run)
    hudCache.showInst, hudCache.canReset = showInst, nil
    f.lockBlock:SetShown(showInst)
    if showInst then
        if f._yLock ~= y then
            f._yLock = y
            f.lockBlock:ClearAllPoints()
            f.lockBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
            f.lockBlock:SetHeight(36)
        end
        f.lockLine:SetShown(not fl)
        f.lockCountFs:SetText(("%d/%d"):format(lockCount, CAP))
        local lc = (lockCount >= CAP and C.emberRim) or (lockCount >= CAP - 1 and C.amber) or C.text2
        f.lockCountFs:SetTextColor(lc[1], lc[2], lc[3], 1)
        f.lockMeta:SetText(ns.Lockouts.StartText(lockCount, nextFreeIn))
        f.lockMeta:SetTextColor(lc[1], lc[2], lc[3], 1)
        local full = lockCount >= CAP
        f.lockMeta:SetShown(full)
        for i = 1, CAP do f.pips[i]._track:SetShown(not full) end
        updatePips(f.pips, lockCount, fl)
        f.resetBtn:SetShown(cfg.showResetBtn)
        if cfg.showResetBtn then
            hudCache.canReset = styleResetButton(f.resetBtn, false, fl, lockCount, nextFreeIn)
        end
        y = y + 38
    end

    -- Loot list: one row per item, scrollable, 3 rows or 8 once expanded
    local showLoot = cfg.showLootTicker and true or false
    local items = showLoot and lootItems() or NO_ITEMS
    local totalDrops = #items
    local sortKey = cfg.lootSort == "latest" and "latest" or "value"
    if f._lootOrder ~= sortKey then
        -- A new order starts at its top, whether it was picked here or in the settings
        f._lootOrder = sortKey
        lootOffset, lootHeld = 0, false
    end
    if totalDrops == 0 then
        lootExpanded = false
        lootOffset, lootHeld = 0, false
    elseif lootOffset > 0 and lootHeld then
        holdScroll(items, f.lootRows)
    end
    lootSeen = ns.db.session and ns.db.session.dropSerial or 0
    local baseRows = math.max(1, math.min(cfg.lootLines or 3, 5))
    if totalDrops <= baseRows then lootExpanded = false end
    local maxRows = lootExpanded and LOOT_MAX_EXPANDED or baseRows
    f.lootBlock:SetShown(showLoot)
    if showLoot then
        ensureLootRows(f)
        local maxOff = math.max(0, totalDrops - maxRows)
        if lootOffset > maxOff then lootOffset = maxOff end
        if lootOffset < 0 then lootOffset = 0 end
        lootHeld = lootOffset > 0
        if f._yLoot ~= y then
            f._yLoot = y
            f.lootBlock:ClearAllPoints()
            f.lootBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        end
        f.lootLine:SetShown(not fl)
        local ltCol = fl and metaCol or C.text2
        if f._ltCol ~= ltCol then
            f._ltCol = ltCol
            f.lootTitle:SetText(L.SEC_LOOT)
            f.lootTitle:SetTextColor(ltCol[1], ltCol[2], ltCol[3], 1)
        end
        local shown = (totalDrops > 0) and math.min(maxRows, totalDrops - lootOffset) or 0
        f.lootSortBtn:SetShown(totalDrops > 1)
        ns.Media.SetIcon(f.lootSortBtn.ico, sortKey == "latest" and "sort-latest" or "sort-value")
        local tip, lootTip = _G.GameTooltip, ns.LootTip
        local pinned = shown > 0 and totalDrops > shown and lastRowItem(items, shown, f.lootRows[shown], now) or nil
        f._lootPinned = pinned
        lootLastRow = f.lootRows[shown]
        local shownValue, readable = 0, true
        for i = 1, #f.lootRows do
            local r = f.lootRows[i]
            local prevItem = r._item
            if i <= shown then
                local it = i == shown and pinned or items[lootOffset + i]
                r._item = it
                local val = it.totalValue or 0
                local qty = it.count or 1
                local add = freshQty(it, now)
                local pend = it.pendingQualityCheck and true or false
                if not pend then shownValue = shownValue + val end
                local src = it.source
                local nm = it.name or "?"
                local ico = it.icon or 134400
                local qual = it.quality
                if not (r:IsShown() and prevItem == it and r._cQty == qty and r._cVal == val
                    and r._cSrc == src and r._cFl == fl and r._cName == nm
                    and r._cIcon == ico and r._cQual == qual and r._cAdd == add and r._cPend == pend) then
                    r._cQty, r._cVal, r._cSrc, r._cFl = qty, val, src, fl
                    r._cName, r._cIcon, r._cQual, r._cAdd, r._cPend = nm, ico, qual, add, pend
                    r:Show()
                    ns.Media.SetTex(r.icon, ico)
                    local hasQty = (qty > 1)
                    r._blank = not ns.Media.SetText(r.name, nm)
                    local ignored = src == "CUSTOM" and val == 0
                    if ignored then
                        r.name:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                    elseif fl and qual == 0 then
                        r.name:SetTextColor(0.80, 0.83, 0.88, 1)
                    elseif fl and qual == 3 then
                        r.name:SetTextColor(0.42, 0.76, 1.0, 1)
                    else
                        local qr, qg, qb = UI.QualityTextColor(qual)
                        r.name:SetTextColor(qr, qg, qb, 1)
                    end
                    r.val:SetText(pend and "–" or ns.FormatGold(val, true))
                    local vc = (ignored or pend) and C.textDim or UI.MoneyColorNum(val, false)
                    r.val:SetTextColor(vc[1], vc[2], vc[3], 1)
                    r.qty:SetText(hasQty and ("×" .. qty) or "")
                    r.qty:SetShown(hasQty)
                    local qc = fl and metaCol or C.text3
                    r.qty:SetTextColor(qc[1], qc[2], qc[3], 1)
                    local vw = measureTextW(r.val, 36)
                    local qw = hasQty and (measureTextW(r.qty, 18) + 5) or 0
                    r.glow:SetShown(add ~= nil and not fl)
                    if add and not fl then shimmer(r, it, now) else r._glowItem = nil end
                    r.add:SetShown(add ~= nil)
                    local aw = 0
                    if add then
                        r.add:SetText("+" .. add)
                        r.add:ClearAllPoints()
                        r.add:SetPoint("LEFT", hasQty and r.qty or r.name, "RIGHT", 6, 0)
                        aw = measureTextW(r.add, 18) + 6
                    end
                    r.name:SetWidth(math.max(60, math.min(measureTextW(r.name, 60) + 1, (TILE_W - 20) - 24 - vw - qw - aw - 10)))
                    if prevItem == it and lootTip.IsOwned(r) then lootTip.Show(r, it) end
                end
                if prevItem ~= it and lootTip.IsOwned(r) then lootTip.Show(r, it) end
                if r._blank then
                    -- Written again at the next refresh
                    r._cQty, readable = nil, false
                end
            else
                r._item, r._cQty = nil, nil
                lootTip.Hide(r)
                if r:IsShown() then r:Hide() end
            end
        end
        local showFoot = (totalDrops > baseRows)
        f.lootFoot:SetShown(showFoot)
        if showFoot then
            local rest = totalDrops - shown
            local restValue = -shownValue
            for i = 1, totalDrops do
                if not items[i].pendingQualityCheck then restValue = restValue + (items[i].totalValue or 0) end
            end
            if f._lootRest ~= rest or f._lootRestValue ~= restValue or f._lootWide ~= lootExpanded or f._lootSort ~= sortKey then
                f._lootRest, f._lootRestValue, f._lootWide, f._lootSort = rest, restValue, lootExpanded, sortKey
                local lbl = f.lootExpandBtn.lbl
                local short = lootExpanded and L.LOOT_LESS or L.LOOT_MORE_N:format(rest)
                lbl:SetText(restValue > 0 and not lootExpanded and (short .. " · " .. ns.FormatGold(restValue, true)) or short)
                local room = TILE_W - 20 - 2 - measureTextW(f.lootTitle, 30) - 25 - 8
                if measureTextW(lbl, 40) + 17 > room then lbl:SetText(short) end
                f.lootFoot:SetWidth(measureTextW(lbl, 40) + 17)
            end
            ns.Media.SetIcon(f.lootExpandBtn.ico, lootExpanded and "chevron-up" or "chevron-down")
        elseif tip and tip.IsOwned and tip:IsOwned(f.lootExpandBtn) then
            hideTip()
        end
        local displayRows = lootExpanded and math.min(LOOT_MAX_EXPANDED, math.max(baseRows, totalDrops)) or baseRows
        local rowsAreaH = displayRows * 22
        local restLine = lootExpanded and totalDrops > shown
        f.lootRestLbl:SetShown(restLine)
        f.lootRestVal:SetShown(restLine and f._lootRestValue > 0)
        if restLine then
            -- Scrolled, the rest is above and below. Under the last row "more" would point the wrong way.
            f.lootRestLbl:SetText((lootOffset > 0 and L.LOOT_HIDDEN_N or L.LOOT_MORE_N):format(f._lootRest))
            f.lootRestLbl:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
            f.lootRestVal:SetText(ns.FormatGold(f._lootRestValue, true))
            local rc = UI.MoneyColorNum(f._lootRestValue, false)
            f.lootRestVal:SetTextColor(rc[1], rc[2], rc[3], 1)
        end
        f.lootEmpty:SetShown(totalDrops == 0)
        if totalDrops == 0 then
            f.lootEmpty:SetText(L.HUD_LOOT_EMPTY or "No drops yet")
            local emptyY = -(26 + rowsAreaH * 0.5 - 1)
            if f._lootEmptyY ~= emptyY then
                f._lootEmptyY = emptyY
                f.lootEmpty:ClearAllPoints()
                f.lootEmpty:SetPoint("CENTER", f.lootBlock, "TOP", 0, emptyY)
            end
            local ec = fl and C.text2 or C.text3
            f.lootEmpty:SetTextColor(ec[1], ec[2], ec[3], 1)
        end
        local lootH = 26 + rowsAreaH + 4 + (restLine and 18 or 0)
        if f._lootH ~= lootH then
            f._lootH = lootH
            f.lootBlock:SetHeight(lootH)
        end
        -- Icons and sums without a name are no list: it goes until the client can write the names (FONTS_CHANGED)
        if readable then y = y + lootH else f.lootBlock:Hide() end
    end

    view.finishLayout(f, TILE_W, y + 4, hudAct, fl, showAction)
end

ns.On("LOOT_ADDED", markFresh)

ns.On("SESSION_RELEASED", function()
    freshDrops, lootOffset, lootHeld, lootSeen, lootLastRow = {}, 0, false, 0, nil
    ns.LootTip.Hide()
    local f = view.compact
    if not f then return end
    f._lootPinned = nil
    for _, row in ipairs(f.lootRows) do
        row._glowItem, row._glowUntil = nil, nil
        row._item, row._pressedKey, row._pressedSession = nil, nil, nil
    end
end)
