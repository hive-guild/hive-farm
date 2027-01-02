local _, ns = ...
local HUD, UI, C = ns.HUD, ns.UI, ns.UI.COLOR
local view = HUD.View
local FRAMELESS_META_COL = view.FRAMELESS_META_COL
local TILE_W = view.TILE_W
local applyRunIcon = view.applyRunIcon
local clearJunk = view.clearJunk
local clickJunk = view.clickJunk
local getHudAction = view.getHudAction
local goalProgress = view.goalProgress
local handleNewSessionClick = view.handleNewSessionClick
local hideTip = view.hideTip
local hudCache = view.hudCache
local measureTextW = UI.TextWidth
local resetTooltip = view.resetTooltip
local runDeltaClass = view.runDeltaClass
local runDeltaSlotW = view.runDeltaSlotW
local runTimeClass = view.runTimeClass
local runTimeSlotW = view.runTimeSlotW
local shouldShowInstances = view.shouldShowInstances
local showLockoutTooltip = view.showLockoutTooltip
local showNewSessionTooltip = view.showNewSessionTooltip
local showPlayTip = view.showPlayTip
local showTip = view.showTip
local startRootDrag = view.startRootDrag
local stopRootDrag = view.stopRootDrag
local styleResetButton = view.styleResetButton
local totalText = view.totalText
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
local bestFresh, bestRevision, bestLimit
local tipQueued, tipRow, tipItem

local function flushLootTip()
    tipQueued = false
    local r, it = tipRow, tipItem
    tipRow, tipItem = nil, nil
    if r and it and r._item == it and ns.LootTip.IsOwned(r) then
        ns.LootTip.Show(r, it)
    end
end

local function refreshHoveredTip(row, it, burst)
    if not burst then
        tipRow, tipItem = nil, nil
        ns.LootTip.Show(row, it)
        return
    end
    if not tipQueued then
        ns.LootTip.Show(row, it)
        if C_Timer and type(C_Timer.After) == "function" then
            tipQueued = true
            C_Timer.After(0, flushLootTip)
        end
    else
        tipRow, tipItem = row, it
    end
end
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
    bestFresh = nil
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
    bestFresh = nil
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

local function betterDrop(entry, best, positions, last, now)
    local qty = freshQty(entry, now)
    if not qty or (positions[entry] or 0) < last then return best end
    local a = qty * (entry.unitValue or 0)
    local b = freshDrops[best].qty * (best.unitValue or 0)
    if a > b or (a == b and positions[entry] < positions[best]) then return entry end
    return best
end

-- Sorted by value, a drop further down would go unnoticed. The best one takes the last row for a moment, unless
-- that row's own item just dropped and is worth more. With the newest first, fresh drops are on top anyway.
-- Under the mouse the last row keeps what it shows, until the wheel moves the list.
local function lastRowItem(items, last, row, now)
    if lootOffset > 0 or lootWheel then return nil end
    local hovered = rowHovered(row)
    if not hovered and (ns.db.hud.lootSort == "latest" or not next(freshDrops)) then return nil end
    local positions, revision, changed = ns.Tracker.ItemPositions(items)
    if hovered then
        local i = positions[row._item]
        return i and i > last and row._item or nil
    end
    -- One edit preserves the relative order of every other row. Only the edit
    -- and the row pushed past the cutoff can beat a still eligible winner.
    -- Check the edit even on a second paint: bag events can precede LOOT_ADDED.
    if bestFresh and last == bestLimit and (positions[bestFresh] or 0) >= last and freshQty(bestFresh, now)
        and changed ~= nil and changed ~= bestFresh and revision <= bestRevision + 1 then
        local winner = changed and betterDrop(changed, bestFresh, positions, last, now) or bestFresh
        bestFresh = betterDrop(items[last], winner, positions, last, now)
        bestRevision = revision
        return positions[bestFresh] > last and bestFresh or nil
    end
    -- Rebuild on expiry, batch revaluation, loss of the leader or a different row count.
    local best, bestValue
    for entry, d in pairs(freshDrops) do
        if d.untilAt > now then
            local value = d.qty * (entry.unitValue or 0)
            if not best or value >= bestValue then
                local i = positions[entry]
                if i and i >= last and (not best or value > bestValue or i < best) then
                    best, bestValue = i, value
                end
            end
        end
    end
    bestFresh, bestRevision, bestLimit = items[best], revision, last
    return best and best > last and bestFresh or nil
end

function view.buildCompact(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetWidth(TILE_W)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.sheen = UI.Sheen(f, 44)
    f.border = UI.Border(f, C.edge, 0.60)

    -- Header bar (38px: the horse, HIVE FARM, borderless ghost controls)
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    f.head:SetHeight(38)
    f.headRule = f.head:CreateTexture(nil, "ARTWORK")
    f.headRule:SetPoint("BOTTOMLEFT", 10, 0)
    f.headRule:SetPoint("BOTTOMRIGHT", -10, 0)
    f.headRule:SetHeight(1)
    UI.SetColor(f.headRule, C.edge, 0.74)
    f.stateLine = UI.StateLine(f.head)
    f.stateLine:SetPoint("BOTTOMLEFT", 10, 0)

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

    f.winBtn = view.menuButton(f.head, 24)
    f.winBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -2, 0)

    f.swapBtn = UI.IconButton(f.head, 24, "collapse", C.text2, C.white, function()
        HUD.SwapMode()
    end, true)
    f.swapBtn:SetPoint("RIGHT", f.winBtn, "LEFT", -2, 0)
    wireTip(f.swapBtn, L.MODE_MICRO, L.TIP_SWAP_TO_MICRO)

    f.gphBlock = CreateFrame("Button", nil, f)
    f.gphBlock:SetWidth(TILE_W - 2)
    f.gphBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -39)
    f.gphBlock:EnableMouse(true)
    view.navigate(f.gphBlock)

    f.dot = UI.Disc(f.gphBlock, 7)
    f.dot:SetPoint("TOPLEFT", 11, -10)
    UI.Tint(f.dot, C.edge2)

    f.clock = UI.Text(f.gphBlock, 12, C.text2, "num")
    f.clock:SetPoint("LEFT", f.dot, "RIGHT", 7, 0)

    f.bagWarn = UI.Text(f.gphBlock, 12, C.amber, "strong")
    f.bagWarn:SetPoint("RIGHT", f.gphBlock, "TOPRIGHT", -11, -13)
    f.bagIco = UI.Unsnap(f.gphBlock:CreateTexture(nil, "ARTWORK"))
    f.bagIco:SetSize(12, 12)
    f.bagIco:SetPoint("RIGHT", f.bagWarn, "LEFT", -4, 0)
    ns.Media.SetIcon(f.bagIco, "bag")

    f.gph = UI.Text(f.gphBlock, 28, C.gold, "num")
    f.gph:SetPoint("LEFT", f.gphBlock, "TOPLEFT", 10, -39)
    f.gphUnit = UI.Text(f.gphBlock, 13, C.text3, "body")
    f.gphUnit:SetPoint("BOTTOMLEFT", f.gph, "BOTTOMRIGHT", 2, 4)
    f.gphUnit:SetText(L.GPH_SUFFIX)

    f.totalVal = UI.Text(f.gphBlock, 18, C.text, "num")
    f.totalVal:SetPoint("RIGHT", f.gphBlock, "TOPRIGHT", -11, -40)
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
    UI.ShowWhen(f.goalRow, false)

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
    UI.ShowWhen(f.deSlot, false)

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

    -- The whole run row opens the routes for this instance.
    f.runBlock = CreateFrame("Button", nil, f)
    f.runBlock:SetWidth(TILE_W - 20)
    f.runBlock:EnableMouse(true)
    view.navigate(f.runBlock, true)

    -- The lockout controls may first appear after entering combat.
    f.lockBlock = CreateFrame("Frame", nil, f)
    f.lockBlock:SetWidth(TILE_W - 20)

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

    f.lootTitle = UI.Text(f.lootBlock, 13, C.text2, "strong")
    f.lootTitle:SetPoint("LEFT", f.lootBlock, "TOPLEFT", 2, -15) -- the middle of the header line, as for the sum on the right
    f.lootTitle:SetText(L.SEC_LOOT)

    f.lootEmpty = UI.Hint(f.lootBlock)
    f.lootEmpty:SetJustifyH("CENTER")
    f.lootEmpty:SetText(L.HUD_LOOT_EMPTY or "No drops yet")
    UI.ShowWhen(f.lootEmpty, false)

    -- Rows grow with the visible part of the list.
    f.lootRows = {}

    return f
end

-- Keep the hit areas stable. Draw the goal, timer and lockouts on first use.
local function buildGoal(f)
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
    f.goalRow:SetScript("OnEnter", function(self)
        UI.SetColor(f.goalHl, C.stone3, 0.42)
        view.showGoalTooltip(self)
    end)
    f.goalRow:SetScript("OnLeave", function()
        UI.SetColor(f.goalHl, C.stone3, 0)
        hideTip()
    end)
    f.goalRow:SetScript("OnClick", function()
        hideTip()
        view.editGoal(f)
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
    for quarter = 1, 3 do
        local tick = f.goalTrack:CreateTexture(nil, "OVERLAY")
        tick:SetPoint("LEFT", f.goalTrack, "LEFT", (TILE_W - 24) * quarter / 4, 0)
        tick:SetSize(2, 4)
        UI.SetColor(tick, C.void, 0.9)
    end
end

local function buildRun(f)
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
    f.runPb:SetPoint("RIGHT", f.runBlock, "RIGHT", -2, 9)
    f.runPb:SetJustifyH("RIGHT")
    f.runPb:SetWordWrap(false)

    f.runPbIco = view.recordIcon(f.runBlock, f.runPb)

    -- Hidden live glyph-width probe (same font/scale as f.runTime, never shown visually)
    f.runMeasure = UI.Text(f.runBlock, 12, C.text, "num")
    f.runMeasure:SetPoint("TOPLEFT", f.runBlock, "TOPLEFT", 0, 0)
    f.runMeasure:SetWordWrap(false)
    f.runMeasure:SetAlpha(0)
    f._runSlotCache = {}
end

local function buildLockouts(f)
    local L = ns.L
    f.lockLine = f.lockBlock:CreateTexture(nil, "ARTWORK")
    f.lockLine:SetPoint("TOPLEFT", 0, 0)
    f.lockLine:SetPoint("TOPRIGHT", 0, 0)
    f.lockLine:SetHeight(1)
    UI.SetColor(f.lockLine, C.edge, 0.50)

    f.lockTipHit = CreateFrame("Frame", nil, f.lockBlock)
    f.lockTipHit:SetPoint("TOPLEFT", 0, -4)
    f.lockTipHit:SetSize(162, 28)
    view.hoverMouse(f.lockTipHit, not view.lastMousePass)
    f.lockTipHit:RegisterForDrag("LeftButton")
    f.lockTipHit:SetScript("OnDragStart", startRootDrag)
    f.lockTipHit:SetScript("OnDragStop", stopRootDrag)
    f.lockTipHit:SetScript("OnEnter", showLockoutTooltip)
    f.lockTipHit:SetScript("OnLeave", hideTip)

    view.buildLockStatus(f, f.lockBlock, false)

    f.resetBtn = UI.ActionButton(f.lockBlock, 90, 24, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    f.resetBtn:SetPoint("TOPRIGHT", 0, -6)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)
    view.hoverMouse(f.resetBtn, not view.lastMousePass)
end

local function ensureLootRows(f, count, total)
    for i = #f.lootRows + 1, count do
        local r = CreateFrame("Frame", nil, f.lootBlock)
        r:SetSize(TILE_W - 20, 22)
        r:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 24)
        r:EnableMouse(true)
        r:SetMouseClickEnabled(not view.lastMousePass)
        r:RegisterForDrag("LeftButton")
        r:SetScript("OnDragStart", startRootDrag)
        r:SetScript("OnDragStop", stopRootDrag)
        r.glow = r:CreateTexture(nil, "BACKGROUND", nil, -1)
        r.glow:SetAllPoints(r)
        UI.SetColor(r.glow, C.gold, 0.08)
        UI.ShowWhen(r.glow, false)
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
        r:SetScript("OnHide", function(self)
            self._pressedItem = nil
            ns.LootTip.Hide(self)
        end)
        r:SetScript("OnMouseDown", function(self, btn)
            if btn == "RightButton" then self._pressedItem = self._item end
        end)
        r:SetScript("OnMouseUp", function(self, btn)
            if btn ~= "RightButton" then return end
            local item = self._pressedItem
            self._pressedItem = nil
            if not item or item ~= self._item then return end
            if self.IsMouseOver and not self:IsMouseOver() then return end
            if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
            ns.LootTip.Hide()
            ns.ItemRules.ShowEntry(self, item, true)
        end)
        r.icon = UI.ItemIcon(r, 18)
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
        UI.ShowWhen(r.qty, false)
        r.add = UI.Text(r, 12, C.gold, "num")
        UI.ShowWhen(r.add, false)
        if view.lastFrameless then
            UI.SetFloatingLegibility(r.add, true, 12, "num")
            UI.SetFloatingLegibility(r.name, true, 12, "body")
            UI.SetFloatingLegibility(r.qty, true, 12, "num")
            UI.SetFloatingLegibility(r.val, true, 12, "num")
        end
        r:Hide()
        f.lootRows[i] = r
    end

    if f.lootFoot or total < 2 then return end
    local L = ns.L
    -- Quiet inline header expand toggle (shown only when more drops exist than base rows; zero height shift)
    f.lootFoot = CreateFrame("Frame", nil, f.lootBlock)
    f.lootFoot:SetSize(84, 18)
    f.lootFoot:SetPoint("TOPRIGHT", f.lootBlock, "TOPRIGHT", 0, -6)
    UI.ShowWhen(f.lootFoot, false)

    -- Even the long list can leave items out. Then a last line adds them up.
    f.lootRestLbl = UI.Text(f.lootBlock, 12, C.text3, "body")
    f.lootRestLbl:SetPoint("LEFT", f.lootBlock, "TOPLEFT", 24, -26 - LOOT_MAX_EXPANDED * 24 - 9)
    f.lootRestVal = UI.Text(f.lootBlock, 12, C.goldCoin, "num")
    f.lootRestVal:SetPoint("RIGHT", f.lootBlock, "TOPRIGHT", -1, -26 - LOOT_MAX_EXPANDED * 24 - 9)
    if view.lastFrameless then
        UI.SetFloatingLegibility(f.lootRestLbl, true, 12, "body")
        UI.SetFloatingLegibility(f.lootRestVal, true, 12, "num")
    end

    -- The order of the list, right where it is read. A click switches it.
    local sortBtn = UI.LootSortButton(f.lootBlock, false, function(latest)
        ns.db.hud.lootSort = latest and "latest" or "value"
        ns.Emit("HUD_CHANGED")
    end)
    sortBtn:SetPoint("LEFT", f.lootTitle, "RIGHT", 1, 0)
    sortBtn.tint = view.lastFrameless and FRAMELESS_META_COL or C.text3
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
        UI.FloatingShade(sortBtn, sortBtn.ico, true)
        UI.FloatingShade(expBtn, expBtn.ico, true)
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
    UI.StylePlayback(f.playBtn, stats.running, stats.hasData or stats.autoPauseReason, frameless)

    local showNew = confirming or stats.hasData or false
    UI.ShowWhen(f.newBtn, showNew)
    local playW = showNew and 170 or (TILE_W - 20)
    if f._playW ~= playW then
        f._playW = playW
        f.playBtn:SetWidth(playW)
        f.playBtn:RefreshLayout()
    end

    if confirming then
        f.newBtn:SetSoftDisabled(false)
        f.newBtn:SetAction("clear", L.BTN_CONFIRM)
        f.newBtn:SetPalette(C.emberBg, C.emberBgHover, C.ember, C.emberRim, C.emberRim, C.emberRim, 0.95)
        f.newBtn:SetFrameless(false)
    elseif showNew then
        f.newBtn:SetAction("plus", L.BTN_NEW_SHORT)
        f.newBtn:SetPalette(C.stone, C.stone3, C.stone, C.edge2, C.text2, C.text3, 1)
        f.newBtn:SetSoftDisabled(false)
        f.newBtn:SetFrameless(frameless)
    end
end

local function setSplitValue(fs, copper, whole, idleCol)
    local c = copper ~= 0 and UI.MoneyColorNum(copper, false) or idleCol
    if fs._splitCopper == copper and fs._splitWhole == whole and fs._splitCol == c then return end
    fs._splitCopper, fs._splitWhole, fs._splitCol = copper, whole, c
    local text = UI.PartText(copper, whole)
    -- Near break-even, two large amounts may differ by only a few copper.
    local tight = whole == "coins" and #text >= 11
    if fs._splitTight ~= tight then
        fs._splitTight = tight
        ns.Media.SetFont(fs, tight and 12 or 13, "num")
    end
    if tight then text = text:gsub(" ", "") end
    fs:SetText(text)
    fs:SetTextColor(c[1], c[2], c[3], 1)
end

function view.colorRate(f, color)
    f._gphCol = color
    f.gph:SetTextColor(color[1], color[2], color[3], 1)
end

-- Price rules can push a single stack into millions of gold. Only measure
-- unusually wide pairs. Ordinary ticks need no font changes or width reads.
function view.fitRate(f, floating)
    local rate, total = f._gphStr, f.totalVal:IsShown() and f._totStr or ""
    local wide = #rate + #total > 13 or ns.Media.HudFontPath() ~= nil
    if not wide and not f._tightRate then return end
    if f._fitRate == rate and f._fitTotal == total and f._fitUnit == f._unitStr then return end
    f._fitRate, f._fitTotal, f._fitUnit = rate, total, f._unitStr
    if f._tightRate then
        UI.SetFloatingLegibility(f.gph, floating, 28, "num")
        UI.SetFloatingLegibility(f.totalVal, floating, 18, "num")
        f._tightRate = nil
    end
    if not wide then return end
    local room = TILE_W - 36 - (f._unitStr ~= "" and measureTextW(f.gphUnit, 22) or 0)
    local size = 28
    while size > 16 and measureTextW(f.gph) + (total ~= "" and measureTextW(f.totalVal) or 0) > room do
        size = size - 4
        UI.SetFloatingLegibility(f.gph, floating, size, "num")
        UI.SetFloatingLegibility(f.totalVal, floating, size / 2 + 4, "num")
        f._tightRate = true
    end
end

-- The bar links the current time to the difference from the best on this route.
-- No comparable run means no bar. Repaint only when a whole pixel changes.
function view.showPace(f, elapsed, best, paused, floating)
    local line = f.pace
    if not best or best <= 0 or elapsed <= 0 then
        if line and line:IsShown() then
            line:Hide()
            line.track:Hide()
            if line.edge then line.edge:Hide() end
        end
        return
    end
    if not line then
        line = f.runBlock:CreateTexture(nil, "ARTWORK", nil, 1)
        line:SetHeight(3)
        line.track = f.runBlock:CreateTexture(nil, "BORDER")
        line.track:SetPoint("TOPLEFT", line, "TOPLEFT")
        line.track:SetHeight(3)
        UI.SetColor(line.track, C.edge, 0.86)
        line.edge = f.runBlock:CreateTexture(nil, "BACKGROUND")
        line.edge:SetPoint("TOPLEFT", line.track, "TOPLEFT", -1, 1)
        line.edge:SetPoint("BOTTOMRIGHT", line.track, "BOTTOMRIGHT", 1, -1)
        line.edge:SetColorTexture(0, 0, 0, 0.85)
        f.pace = line
    end
    if line.start ~= f._paceX then
        line.start = f._paceX
        line:ClearAllPoints()
        line:SetPoint("LEFT", f.runTime, "LEFT", f._paceX, 0)
    end
    if line.track.pixels ~= f._paceWidth then
        line.track.pixels = f._paceWidth
        line.track:SetWidth(f._paceWidth)
    end
    local width = math.max(1, math.floor(f._paceWidth * math.min(1, elapsed / best) + 0.5))
    if line.pixels ~= width then
        line:SetWidth(width)
        line.pixels = width
    end
    local color = paused and C.text3 or elapsed >= best and C.amber or C.ok
    if line.tint ~= color then
        UI.SetColor(line, color, 0.76)
        line.tint = color
    end
    if line.edge then line.edge:SetShown(floating and true or false) end
    if not line:IsShown() then
        line.track:Show()
        line:Show()
    end
end

-- ---------------------------------------------------------------------------
-- Layout routines (100% non-secure frames -> safe in combat too)
-- ---------------------------------------------------------------------------
-- With a comparable record, put both reference values on the right, one
-- above the other. On a first visit only long names need a second line.
local function activeRun(f, run, fl, metaCol)
    local elapsed = run.elapsed
    f.runTime:SetWidth(0)
    f.runTime:SetText(UI.TickDuration(elapsed, false))
    local timeW = runTimeSlotW(f, elapsed, measureTextW(f.runTime, 40))
    hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = elapsed, timeW, runTimeClass(elapsed)
    local timeCol = run.paused and C.amber or C.text
    f.runTime:SetTextColor(timeCol[1], timeCol[2], timeCol[3], 1)

    local width, right, deltaW = TILE_W - 20, 2
    if run.pb then
        local delta = run.delta or 0
        local split = ns.FormatDelta(delta)
        local dc = run.paused and C.amber or (delta == 0 and C.text2 or (run.pace == "ahead" and C.okText or C.amber))
        f.runDelta:SetText(split)
        f.runDelta:SetTextColor(dc[1], dc[2], dc[3], 1)
        deltaW = runDeltaSlotW(f, delta, measureTextW(f.runDelta, 38))
        hudCache.runDeltaStr, hudCache.runDeltaSlotW, hudCache.runDeltaClass, hudCache.runDeltaCol =
            split, deltaW, runDeltaClass(delta), dc
        f.runPb:SetText(ns.FormatDuration(run.pb))
        f.runPb:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
        right = right + measureTextW(f.runPb, 40) + 4 + 12 + 8
    else
        f.runDelta:SetText(run.paused and ns.L.PAUSED or ns.L.NO_PB_YET)
        local rc = run.paused and C.amber or metaCol
        f.runDelta:SetTextColor(rc[1], rc[2], rc[3], 1)
    end
    f.runPbIco:SetShown(run.pb ~= nil)
    f.runPb:SetShown(run.pb ~= nil)
    f.runDelta:Show()

    local name = run.name or ""
    if not f._zoneWidth or f._zoneName ~= name or f._zoneRight ~= right then
        f.runZone:SetWidth(0)
        ns.Media.SetFont(f.runZone, 13, "strong")
        ns.Media.SetText(f.runZone, name)
        f._zoneName, f._zoneRight, f._zoneWidth = name, right, measureTextW(f.runZone)
        if f._zoneWidth > width - 43 - right and ns.Instances.ShortName(name) ~= name then
            ns.Media.SetText(f.runZone, ns.Instances.ShortName(name))
            f._zoneWidth = measureTextW(f.runZone)
        end
        if f._zoneWidth > width - 43 - right then
            ns.Media.SetFont(f.runZone, 12, "strong")
            f._zoneWidth = measureTextW(f.runZone)
        end
    end
    local statusW = not run.pb and measureTextW(f.runDelta, 52) + 8 or 0
    local tall = run.pb or f._zoneWidth > width - (2 + 18 + 6 + timeW + 5) - right - statusW
    local icon = applyRunIcon(f, run, run.paused, tall and 24 or 12, tall and 32 or 18)
    local start = 2 + icon + (tall and 9 or 6)
    f.runTime:ClearAllPoints()
    f.runTime:SetPoint("LEFT", f.runIco, "RIGHT", tall and 9 or 6, tall and -9 or 0)
    f.runZone:ClearAllPoints()
    if tall then
        f.runZone:SetPoint("LEFT", f.runIco, "RIGHT", 9, 10)
        f.runZone:SetWidth(width - start - right)
    else
        f.runZone:SetPoint("LEFT", f.runIco, "RIGHT", 6 + timeW + 5, 0)
        f.runZone:SetWidth(width - start - timeW - 5 - right - statusW)
    end
    local ink = tall and C.text or C.text2
    f.runZone:SetTextColor(ink[1], ink[2], ink[3], 1)
    f.runZone:Show()
    if run.pb then
        f._paceX = timeW + 8
        f._paceWidth = math.max(1, width - start - f._paceX - 2 - deltaW - 8)
        view.showPace(f, elapsed, run.pb, run.paused, fl)
    end
    return tall and 48 or 30
end

function view.layoutCompact(f, stats, run, lockCount, nextFreeIn, now, sameRun, burst)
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
        UI.SetColor(f.bg, C.void, alpha)
        f.sheen:SetShown(not fl and alpha >= 0.4)
        f.keyline:SetShown(not fl and alpha >= 0.25)
        f.border:SetShown(not fl)
        f.headRule:SetShown(not fl)
        f.stateLine:SetShown(not fl)
        f.lockIco:SetShown(locked)
        UI.FloatingShade(f.head, f.lockIco, fl and locked)
    end

    if stats.running then
        if f._dotState ~= "run" then
            f._dotState = "run"
            UI.Tint(f.dot, C.ok, 1)
            UI.Tint(f.stateLine, C.ok, 0.9)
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
            UI.Tint(f.dot, C.amber, 1)
            UI.Tint(f.stateLine, C.amber, 0.9)
            f.clock:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        end
        local cStr = UI.TickDuration(stats.elapsed, true) .. " · " .. UI.PauseLabel(stats.autoPauseReason)
        if f._clockStr ~= cStr then
            f._clockStr = cStr
            f.clock:SetText(cStr)
        end
    else
        local rc = fl and C.text2 or C.text3
        if f._dotState ~= "ready" or f._readyCol ~= rc then
            f._dotState, f._readyCol = "ready", rc
            UI.Tint(f.dot, C.edge2, 1)
            UI.Tint(f.stateLine, C.edge2, 0)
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
        gphCol = fl and C.text2 or C.text3
        unitCol = gphCol
    end
    if f._gphCol ~= gphCol then
        view.colorRate(f, gphCol)
    end
    if f._unitCol ~= unitCol then
        f._unitCol = unitCol
        f.gphUnit:SetTextColor(unitCol[1], unitCol[2], unitCol[3], 1)
    end
    hudCache.shownGph, hudCache.gphKey, hudCache.gphStr, hudCache.gphCol = shownGph, gphKey, gphStr, gphCol

    UI.ShowWhen(f.totalVal, cfg.showSessionTotal and not early)
    local pendingNote = cfg.showSessionTotal and stats.pendingCount > 0
    UI.ShowWhen(f.totalLbl, pendingNote)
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

    view.fitRate(f, fl)
    local lowBags = type(stats.freeBagSlots) == "number" and stats.freeBagSlots <= ns.Tracker.BAG_WARNING
    UI.ShowWhen(f.bagWarn, lowBags)
    UI.ShowWhen(f.bagIco, lowBags)
    UI.FloatingShade(f.gphBlock, f.bagIco, fl and lowBags)
    if lowBags then
        if f._bagSlots ~= stats.freeBagSlots then
            f._bagSlots = stats.freeBagSlots
            f.bagWarn:SetText(L.BAGS_LOW:format(stats.freeBagSlots))
            local c = stats.freeBagSlots <= 2 and C.emberRim or C.amber
            f.bagWarn:SetTextColor(c[1], c[2], c[3], 1)
            f.bagIco:SetVertexColor(c[1], c[2], c[3], 1)
        end
    end

    -- Only a run timer without a session needs a hint.
    local hint = run.active and not run.paused and not isLiveOrData and not stats.autoPauseReason
    local showSplit = cfg.showSplit and isLiveOrData
    UI.ShowWhen(f.readyHint, hint)
    UI.ShowWhen(f.splitLbl1, showSplit)
    UI.ShowWhen(f.splitVal1, showSplit)
    UI.ShowWhen(f.splitDot, showSplit)
    UI.ShowWhen(f.splitLbl2, showSplit)
    UI.ShowWhen(f.splitVal2, showSplit)
    local wellH = pendingNote and 70 or 60
    if hint then
        if not f._readyHintSet then
            f._readyHintSet = true
            f.readyHint:SetText(L.HUD_RUN_READY_HINT)
            f.readyHint:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        end
        wellH = 88
    elseif showSplit then
        -- The two parts add up to the value above. Without room for a third number,
        -- repairs and consumables come off the part that is already in the bag.
        local first, second, whole = UI.SplitShown(shownTotal,
            (estimated and stats.confirmed or stats.rawCopper) - stats.deductedCosts)
        if f._splitEst ~= estimated or f._splitMeta ~= metaCol or f._splitFl ~= fl then
            f._splitEst, f._splitMeta, f._splitFl = estimated, metaCol, fl
            f.splitLbl1:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
            f.splitLbl2:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
            local splitDotCol = fl and C.text2 or C.edge2
            f.splitDot:SetTextColor(splitDotCol[1], splitDotCol[2], splitDotCol[3], 1)
            f.splitLbl1:SetText(estimated and L.STATS_SORT_SAFE or L.RAW_GOLD)
            f.splitLbl2:SetText(estimated and L.HUD_EST or L.STATS_TIP_VENDOR_LBL)
        end
        setSplitValue(f.splitVal1, first, whole, metaCol)
        setSplitValue(f.splitVal2, second, whole, metaCol)
        wellH = 88
    end

    local goalGold = tonumber(cfg.goldGoal) or 0
    local showGoal = (goalGold > 0)
    UI.ShowWhen(f.goalRow, showGoal)
    if showGoal then
        if not f.goalIco then buildGoal(f) end
        if f._goalFl ~= fl then
            f._goalFl = fl
            UI.FloatingShade(f.goalRow, f.goalIco, fl)
            UI.SetFloatingLegibility(f.goalTxt, fl, 12, "num")
            UI.SetFloatingLegibility(f.goalTargetFs, fl, 12, "body")
            UI.SetFloatingLegibility(f.goalPct, fl, 12, "num")
        end
        local goalCopper = goalGold * 10000
        local pct = UI.GoalPercent(shownTotal, goalCopper)
        local reached = shownTotal >= goalCopper
        local icoCol = reached and C.okText or C.gold
        local txtCol = reached and C.okText or (shownTotal ~= 0 and UI.MoneyColorNum(shownTotal, true) or metaCol)
        local goalY = -(wellH - 2)
        if f._goalY ~= goalY then
            f._goalY = goalY
            f.goalRow:ClearAllPoints()
            f.goalRow:SetPoint("TOPLEFT", f.gphBlock, "TOPLEFT", 11, goalY)
        end
        if f._goalIcoCol ~= icoCol then
            f._goalIcoCol = icoCol
            f.goalIco:SetVertexColor(icoCol[1], icoCol[2], icoCol[3], 1)
        end
        -- The session value stands right above, unless it is switched off.
        local target = ns.FormatGoal(goalGold)
        local goalTxt = cfg.showSessionTotal and target or totalText(shownTotal, stats)
        if f._goalTxt ~= goalTxt then
            f._goalTxt = goalTxt
            f.goalTxt:SetText(goalTxt)
        end
        if f._goalTxtCol ~= txtCol then
            f._goalTxtCol = txtCol
            f.goalTxt:SetTextColor(txtCol[1], txtCol[2], txtCol[3], 1)
        end
        local goalTargetTxt = cfg.showSessionTotal and "" or "/ " .. target
        if f._goalTargetTxt ~= goalTargetTxt then
            f._goalTargetTxt = goalTargetTxt
            f.goalTargetFs:SetText(goalTargetTxt)
        end
        if f._goalTargetCol ~= metaCol then
            f._goalTargetCol = metaCol
            f.goalTargetFs:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
        end
        local goalMin = ns.GoalMinutes(shownTotal, shownGph)
        hudCache.goalPct, hudCache.goalMinutes = pct, goalMin
        local goalPctTxt = goalProgress(pct, goalMin)
        if f._goalPctTxt ~= goalPctTxt then
            f._goalPctTxt = goalPctTxt
            f.goalPct:SetText(goalPctTxt)
        end
        local pc = reached and C.okText or metaCol
        if f._goalPctCol ~= pc then
            f._goalPctCol = pc
            f.goalPct:SetTextColor(pc[1], pc[2], pc[3], 1)
        end
        UI.ShowWhen(f.goalTrack, not fl)
        UI.PaintGoal(f.goalFill, TILE_W - 24, shownTotal, goalCopper)
        wellH = wellH + 30
    end

    if f._gphH ~= wellH then
        f._gphH = wellH
        f.gphBlock:SetHeight(wellH)
    end
    y = y + wellH + 6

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
    UI.ShowWhen(f.deSlot, showAction)
    if showAction then
        if f._yDe ~= y then
            f._yDe = y
            f.deSlot:ClearAllPoints()
            f.deSlot:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        end
        y = y + 32
    end

    -- A new action or pending price can move the block even within a burst.
    local last = (cfg.showRunTimer and ns.RunReview.Latest(now)) or nil
    local showRun = cfg.showRunTimer and (run.active or run.pbFlash or last ~= nil)
    hudCache.showRun, hudCache.recap = showRun, last
    if not sameRun then
        hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = nil, nil, nil
        hudCache.runDeltaStr, hudCache.runDeltaSlotW, hudCache.runDeltaClass, hudCache.runDeltaCol = nil, nil, nil, nil
    end
    UI.ShowWhen(f.runBlock, showRun)
    if showRun then
        if not f.runTime then buildRun(f) end
        if f._runFl ~= fl then
            f._runFl = fl
            UI.SetFloatingLegibility(f.runTime, fl, 13, "num")
            UI.SetFloatingLegibility(f.runZone, fl, 13, "strong")
            UI.SetFloatingLegibility(f.runPb, fl, 13, "num")
            UI.SetFloatingLegibility(f.runDelta, fl, 13, "num")
            UI.SetFloatingLegibility(f.runMeasure, fl, 13, "num")
        end
        if f._yRun ~= y then
            f._yRun = y
            f.runBlock:ClearAllPoints()
            f.runBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        end
        local height = 30
        UI.ShowWhen(f.runLine, not fl)
        if not run.active or not run.pb then view.showPace(f) end
        if sameRun then
            height = f._runHeight
        elseif run.active then
            height = activeRun(f, run, fl, metaCol)
        elseif last then
            f._zoneName = nil
            ns.Media.SetFont(f.runZone, 13, "strong")
            local flash = last.isNewPB and run.pbFlash
            applyRunIcon(f, last, false, 12, 18, flash)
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
            local room = math.max(24, TILE_W - 68 - measureTextW(f.runTime, 44) - measureTextW(f.runDelta, 70))
            f.runZone:SetWidth(room)
            if flash and last.delta and last.delta < 0 then
                ns.Media.SetText(f.runZone, L.NEW_PB .. "  " .. ns.FormatDelta(last.delta))
                if measureTextW(f.runZone) > room then ns.Media.SetText(f.runZone, L.NEW_PB) end
            else
                ns.Media.SetText(f.runZone, flash and L.NEW_PB or L.RUN_LAST)
            end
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
        if f._runHeight ~= height then
            f._runHeight = height
            f.runBlock:SetHeight(height)
            f.runDelta:ClearAllPoints()
            f.runDelta:SetPoint("RIGHT", f.runBlock, "RIGHT", -2, height == 30 and -1 or -10)
        end
        UI.FloatingShade(f.runBlock, f.runPbIco, fl and f.runPbIco:IsShown())
        y = y + height + 2
    end

    -- Smart Instance Lockouts + calm icon Reset button
    local showInst = shouldShowInstances(lockCount, run)
    hudCache.showInst, hudCache.canReset = showInst, nil
    UI.ShowWhen(f.lockBlock, showInst)
    if showInst then
        if not f.lockMeta then buildLockouts(f) end
        if f._yLock ~= y then
            f._yLock = y
            f.lockBlock:ClearAllPoints()
            f.lockBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
            f.lockBlock:SetHeight(36)
        end
        UI.ShowWhen(f.lockLine, not fl)
        view.updateLockStatus(f, lockCount, nextFreeIn, fl)
        UI.ShowWhen(f.resetBtn, cfg.showResetBtn)
        if cfg.showResetBtn then
            hudCache.canReset = styleResetButton(f.resetBtn, false, fl, lockCount, nextFreeIn)
        end
        y = y + 38
    end

    -- Loot list: one row per item, scrollable, 3 rows or 8 once expanded.
    -- Stay quiet before the session starts and never float an empty header in frameless mode.
    local showLoot = (cfg.showLootTicker and true or false) and (isLiveOrData or stats.autoPauseReason ~= nil)
    local items = showLoot and lootItems() or NO_ITEMS
    local totalDrops = #items
    if showLoot and fl and totalDrops == 0 then showLoot = false end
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
        lootOffset = UI.HoldLootPosition(items, f.lootRows, "_item", lootOffset, lootSeen)
    end
    lootSeen = ns.db.session and ns.db.session.dropSerial or 0
    local baseRows = math.max(1, math.min(cfg.lootLines or 3, 5))
    if totalDrops <= baseRows then lootExpanded = false end
    local maxRows = lootExpanded and LOOT_MAX_EXPANDED or baseRows
    UI.ShowWhen(f.lootBlock, showLoot)
    if showLoot then
        ensureLootRows(f, math.min(totalDrops, maxRows), totalDrops)
        local maxOff = math.max(0, totalDrops - maxRows)
        if lootOffset > maxOff then lootOffset = maxOff end
        if lootOffset < 0 then lootOffset = 0 end
        lootHeld = lootOffset > 0
        if f._yLoot ~= y then
            f._yLoot = y
            f.lootBlock:ClearAllPoints()
            f.lootBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        end
        UI.ShowWhen(f.lootLine, not fl)
        local ltCol = fl and metaCol or C.text2
        if f._ltCol ~= ltCol then
            f._ltCol = ltCol
            f.lootTitle:SetText(L.SEC_LOOT)
            f.lootTitle:SetTextColor(ltCol[1], ltCol[2], ltCol[3], 1)
        end
        local shown = (totalDrops > 0) and math.min(maxRows, totalDrops - lootOffset) or 0
        if f.lootSortBtn then
            UI.ShowWhen(f.lootSortBtn, totalDrops > 1)
            f.lootSortBtn:Sync(sortKey == "latest")
        end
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
                    local wasShown = r:IsShown()
                    local sameIcon = wasShown and r._cIcon == ico
                    local ignored = src == "CUSTOM" and val == 0
                    local nameColKey = ignored and -1 or (fl and qual == 0 and -2) or (fl and qual == 3 and -3) or (qual or 1)
                    local sameName = wasShown and not r._blank and r._cName == nm and r._cFl == fl and r._nameW ~= nil
                    local sameNameCol = wasShown and r._cNameCol == nameColKey
                    r._cQty, r._cVal, r._cSrc, r._cFl = qty, val, src, fl
                    r._cName, r._cIcon, r._cQual, r._cAdd, r._cPend = nm, ico, qual, add, pend
                    if not wasShown then r:Show() end
                    if not sameIcon then ns.Media.SetTex(r.icon, ico) end
                    local hasQty = (qty > 1)
                    if not sameName then
                        r._blank = not ns.Media.SetText(r.name, nm)
                        r._nameW = measureTextW(r.name, 60)
                    end
                    if not sameNameCol then
                        r._cNameCol = nameColKey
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
                    end
                    r.val:SetText(pend and "–" or ns.FormatGold(val, true))
                    local vc = (ignored or pend) and C.textDim or UI.MoneyColorNum(val, false)
                    r.val:SetTextColor(vc[1], vc[2], vc[3], 1)
                    r.qty:SetText(hasQty and ("×" .. qty) or "")
                    UI.ShowWhen(r.qty, hasQty)
                    local qc = add and add == qty and C.gold or (fl and metaCol or C.text3)
                    r.qty:SetTextColor(qc[1], qc[2], qc[3], 1)
                    local vw = measureTextW(r.val, 36)
                    local qw = hasQty and (measureTextW(r.qty, 18) + 5) or 0
                    UI.ShowWhen(r.glow, add ~= nil and not fl)
                    if add and not fl then shimmer(r, it, now) else r._glowItem = nil end
                    -- The count already includes this drop. Show the difference only
                    -- when the player already had some of the stack.
                    local delta = add and add < qty
                    UI.ShowWhen(r.add, delta == true)
                    local aw = 0
                    if delta then
                        r.add:SetText("(+" .. add .. ")")
                        r.add:ClearAllPoints()
                        r.add:SetPoint("LEFT", r.qty, "RIGHT", 4, 0)
                        aw = measureTextW(r.add, 18) + 4
                    end
                    r.name:SetWidth(math.max(60, math.min(r._nameW + 1, (TILE_W - 20) - 24 - vw - qw - aw - 10)))
                    if prevItem == it and lootTip.IsOwned(r) then refreshHoveredTip(r, it, burst) end
                end
                if prevItem ~= it then
                    r._pressedItem = nil
                    if lootTip.IsOwned(r) then refreshHoveredTip(r, it, burst) end
                end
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
        if f.lootFoot then UI.ShowWhen(f.lootFoot, showFoot) end
        if showFoot then
            local rest = totalDrops - shown
            -- The tracker already excludes pending drops and counts actual sales.
            local restValue = stats.itemCopper - shownValue
            if f._lootRest ~= rest or f._lootRestValue ~= restValue or f._lootWide ~= lootExpanded
                or f._lootSort ~= sortKey or f._lootStart ~= lootOffset or f._lootTotal ~= totalDrops then
                f._lootRest, f._lootRestValue, f._lootWide, f._lootSort = rest, restValue, lootExpanded, sortKey
                f._lootStart, f._lootTotal = lootOffset, totalDrops
                local lbl = f.lootExpandBtn.lbl
                local short = lootOffset > 0 and L.LOOT_RANGE_FMT:format(lootOffset + 1, lootOffset + shown, totalDrops)
                    or (lootExpanded and L.LOOT_LESS or L.LOOT_MORE_N:format(rest))
                local suffix = lootExpanded and lootOffset > 0 and L.LOOT_LESS
                    or (not lootExpanded and restValue > 0 and ns.FormatGold(restValue, true))
                lbl:SetText(suffix and (short .. " · " .. suffix) or short)
                local room = TILE_W - 20 - 2 - measureTextW(f.lootTitle, 30) - 25 - 8
                if measureTextW(lbl, 40) + 17 > room then lbl:SetText(short) end
                f.lootFoot:SetWidth(measureTextW(lbl, 40) + 17)
            end
            if f._expandIcon ~= lootExpanded then
                f._expandIcon = lootExpanded
                ns.Media.SetIcon(f.lootExpandBtn.ico, lootExpanded and "chevron-up" or "chevron-down")
            end
        elseif f.lootExpandBtn and tip and tip.IsOwned and tip:IsOwned(f.lootExpandBtn) then
            hideTip()
        end
        local displayRows = totalDrops == 0 and 1
            or (lootExpanded and math.min(LOOT_MAX_EXPANDED, math.max(baseRows, totalDrops)) or baseRows)
        local rowsAreaH = displayRows * 24
        local restLine = lootExpanded and totalDrops > shown
        if f.lootRestLbl then
            UI.ShowWhen(f.lootRestLbl, restLine)
            UI.ShowWhen(f.lootRestVal, restLine and f._lootRestValue > 0)
        end
        if restLine then
            -- Scrolled, the rest is above and below. Under the last row "more" would point the wrong way.
            local restLbl = (lootOffset > 0 and L.LOOT_HIDDEN_N or L.LOOT_MORE_N):format(f._lootRest)
            if f._restLbl ~= restLbl then
                f._restLbl = restLbl
                f.lootRestLbl:SetText(restLbl)
            end
            if f._restLblCol ~= metaCol then
                f._restLblCol = metaCol
                f.lootRestLbl:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
            end
            if f._restValAmt ~= f._lootRestValue then
                f._restValAmt = f._lootRestValue
                f.lootRestVal:SetText(ns.FormatGold(f._lootRestValue, true))
                local rc = UI.MoneyColorNum(f._lootRestValue, false)
                f.lootRestVal:SetTextColor(rc[1], rc[2], rc[3], 1)
            end
        end
        UI.ShowWhen(f.lootEmpty, totalDrops == 0)
        if totalDrops == 0 then
            f.lootEmpty:SetText(L.HUD_LOOT_EMPTY)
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
        if readable then y = y + lootH else UI.ShowWhen(f.lootBlock, false) end
    else
        if f.lootFoot then UI.ShowWhen(f.lootFoot, false) end
        for i = 1, #f.lootRows do
            local r = f.lootRows[i]
            r._item, r._cQty = nil, nil
            ns.LootTip.Hide(r)
            if r:IsShown() then r:Hide() end
        end
    end

    view.finishLayout(f, TILE_W, y + 4, hudAct, fl, showAction)
end

ns.On("LOOT_ADDED", markFresh)

ns.On("SESSION_RELEASED", function()
    bestFresh, tipRow, tipItem = nil, nil, nil
    freshDrops, lootOffset, lootHeld, lootSeen, lootLastRow = {}, 0, false, 0, nil
    ns.LootTip.Hide()
    local f = view.compact
    if not f then return end
    f._lootPinned = nil
    for _, row in ipairs(f.lootRows) do
        row._glowItem, row._glowUntil = nil, nil
        row._item, row._pressedItem = nil, nil
    end
end)
