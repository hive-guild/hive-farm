-- HUD.lua: Refined obsidian farming HUD with crisp Inter typography (>= 12px),
-- 26x26 HIVE Farm 2C brand icon, borderless ghost header icons (incl. gear),
-- taint-free 1-click Disenchant overlay, quiet 20g+ Big-Drop toast, and zero-alloc idle ticker.
local _, ns = ...

local HUD = {}
ns.HUD = HUD

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5
local TILE_W = 286
local TOAST_W = 360

local root, compactBox, microBox, deBtn, dropToast
local built = false
local inCombat = false
local confirmResetUntil = 0
local lastFrameless = nil
local dropQueue = {}
local dropShowing = false

local function showTip(owner, title, body)
    local tip = _G.GameTooltip
    if not tip or not owner then return end
    tip:SetOwner(owner, "ANCHOR_TOP")
    tip:ClearLines()
    if title then tip:AddLine(title, C.gold[1], C.gold[2], C.gold[3]) end
    if body then tip:AddLine(body, C.text2[1], C.text2[2], C.text2[3], true) end
    tip:Show()
end

local function hideTip()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

local function resetTooltip(owner)
    if ns.Lockouts and ns.Lockouts.ResetTooltip then
        ns.Lockouts.ResetTooltip(owner)
    end
end

local function startRootDrag()
    if not root or (ns.db and ns.db.hud.locked) then return end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
    if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
    root:StartMoving()
end

local function stopRootDrag()
    if not root then return end
    root:StopMovingOrSizing()
    if ns.db then
        local pt, _, relPt, x, y = root:GetPoint(1)
        ns.db.hud.point, ns.db.hud.relPoint = pt, relPt
        ns.db.hud.x, ns.db.hud.y = math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5)
        HUD.Refresh()
    end
end

local function showRunTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    if not tip or not owner or not L then return end
    local run = ns.Tracker.GetRunState()
    if not run or not run.active then return end
    local _, lockCount, _, nextFreeIn = ns.Lockouts.GetSlots()

    tip:SetOwner(owner, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine(run.name or L.RUN_LABEL, C.gold[1], C.gold[2], C.gold[3])
    tip:AddLine(L.TIP_RUN_CURRENT:format(ns.FormatDuration(run.elapsed)), C.text[1], C.text[2], C.text[3])
    if run.pb and run.avg and (run.count or 0) > 0 then
        tip:AddLine(L.TIP_RUN_BEST_AVG:format(
            ns.FormatDuration(run.pb), ns.FormatDuration(run.avg), run.count
        ), C.text2[1], C.text2[2], C.text2[3])
    elseif run.pb then
        tip:AddLine(L.TIP_RUN_BEST_ONLY:format(ns.FormatDuration(run.pb)), C.text2[1], C.text2[2], C.text2[3])
    else
        tip:AddLine(L.TIP_RUN_FIRST, C.text3[1], C.text3[2], C.text3[3])
    end

    if lockCount >= 3 then
        tip:AddLine(" ")
        local hc = lockCount >= CAP - 1 and C.amber or C.gold
        tip:AddLine(L.TIP_PACING_HEAD, hc[1], hc[2], hc[3])
        local nextStr = nextFreeIn and L.NEXT_FREE:format(ns.FormatDuration(nextFreeIn)) or L.ALL_FREE
        tip:AddLine(L.TIP_PACING_SLOTS:format(lockCount, CAP, nextStr), C.text2[1], C.text2[2], C.text2[3])
        if run.elapsed < 720 then
            tip:AddLine(L.TIP_PACING_UNDER:format(ns.FormatDuration(720 - run.elapsed)), C.amber[1], C.amber[2], C.amber[3], true)
        else
            tip:AddLine(L.TIP_PACING_OK, C.okText[1], C.okText[2], C.okText[3], true)
        end
    end
    tip:Show()
end

local function showGphTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    if not tip or not owner or not L or not ns.db then return end
    local stats = ns.Tracker.GetStats()
    local cfg = ns.db.hud
    local pcfg = ns.db.prices
    local useNet = pcfg.deductRepairs or pcfg.deductConsumables
    local shownTotal = useNet and stats.net or stats.gross
    local shownGph = useNet and stats.netGph or stats.gph

    tip:SetOwner(owner, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine(L.SESSION_LABEL, C.gold[1], C.gold[2], C.gold[3])
    tip:AddLine(L.TIP_SESSION_SPLIT:format(
        ns.FormatGold(stats.rawCopper, true), ns.FormatGold(stats.itemCopper, true)
    ), C.text2[1], C.text2[2], C.text2[3])

    local repC = stats.repairCopper or 0
    local consC = stats.consumableCopper or 0
    if repC > 0 or consC > 0 then
        tip:AddLine(L.TIP_COSTS_FMT:format(
            ns.FormatGold(repC, true), ns.FormatGold(consC, true)
        ), C.amber[1], C.amber[2], C.amber[3])
        tip:AddLine(L.TIP_NET_FMT:format(ns.FormatGold(stats.net, true)), C.okText[1], C.okText[2], C.okText[3])
    end

    local goalGold = tonumber(cfg.goldGoal) or 0
    if goalGold > 0 then
        local goalCopper = goalGold * 10000
        local pct = math.floor(math.min(100, (shownTotal / goalCopper) * 100) + 0.5)
        tip:AddLine(" ")
        tip:AddLine(L.TIP_GOAL_PROGRESS:format(
            ns.FormatGold(shownTotal, true), ("%dg"):format(goalGold), pct
        ), C.gold[1], C.gold[2], C.gold[3])
        if shownTotal >= goalCopper then
            tip:AddLine(L.TIP_GOAL_DONE, C.okText[1], C.okText[2], C.okText[3])
        elseif shownGph > 0 then
            local rem = goalCopper - shownTotal
            local etaSec = math.ceil(rem * 3600 / shownGph)
            tip:AddLine(L.TIP_GOAL_ETA:format(ns.FormatDuration(etaSec, etaSec >= 3600)),
                C.text2[1], C.text2[2], C.text2[3])
        else
            tip:AddLine(L.TIP_GOAL_ETA_WAIT, C.text3[1], C.text3[2], C.text3[3])
        end
    end
    tip:Show()
end

local function handleNewSessionClick()
    local now = ns.Now()
    local st = ns.Tracker.GetStats(now)
    if st.hasData and now >= confirmResetUntil then
        confirmResetUntil = now + 4
        HUD.Refresh()
        return
    end
    confirmResetUntil = 0
    ns.Tracker.ResetSession(false)
end

local function shouldShowInstances(lockCount, run)
    local mode = ns.db and ns.db.hud and ns.db.hud.lockoutDisplay or "auto"
    if mode == "off" then return false end
    if mode == "always" then return true end
    local inInst = ns.Lockouts and ns.Lockouts.GetCurrentInstance() ~= nil
    return inInst or (lockCount > 0) or (run and (run.active or run.pbFlash))
end

local function wireTip(btn, titleFn, bodyFn)
    btn:HookScript("OnEnter", function(self)
        showTip(self, type(titleFn) == "function" and titleFn() or titleFn,
            type(bodyFn) == "function" and bodyFn() or bodyFn)
    end)
    btn:HookScript("OnLeave", hideTip)
end

-- ---------------------------------------------------------------------------
-- Compact Tile (Default HUD, 286px fixed width, clean obsidian chrome)
-- ---------------------------------------------------------------------------
local function buildCompact(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetWidth(TILE_W)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.sheen = UI.AddSheen(f, 38)
    f.border = UI.Border(f, C.edge, 0.60)
    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    f.accent:SetHeight(2)
    UI.SetColor(f.accent, C.ember, 0.90)

    f.accentFill = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.accentFill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.accentFill:SetHeight(2)
    f.accentFill:Hide()

    -- Header bar (38px, bold 26x26 2C logo, crisp Inter title, borderless ghost controls)
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -3)
    f.head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -3)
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
    f.icon:SetSize(26, 26)
    f.icon:SetPoint("LEFT", f.head, "LEFT", 10, 0)
    ns.Media.SetTex(f.icon, ns.Media.ICON)

    -- Same HIVE wordmark as the window & tour header (brand consistency), crisp via trilinear mips
    f.title = UI.Unsnap(f.head:CreateTexture(nil, "ARTWORK"))
    f.title:SetSize(math.floor(14 * ns.Media.WORDMARK_RATIO + 0.5), 14)
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    ns.Media.SetTex(f.title, ns.Media.WORDMARK)
    f.title:SetTexCoord(unpack(ns.Media.WORDMARK_COORDS))

    f.sub = UI.Text(f.head, 12, C.text3, "caps")
    f.sub:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
    f.sub:SetText(L.ADDON_SUB)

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

    -- Open, calm GPH & Session area (soft obsidian wash, no nested wireframe box)
    f.gphBlock = CreateFrame("Frame", nil, f)
    f.gphBlock:SetWidth(TILE_W - 20)
    f.gphBlock:EnableMouse(true)
    f.gphBlock:RegisterForDrag("LeftButton")
    f.gphBlock:SetScript("OnDragStart", startRootDrag)
    f.gphBlock:SetScript("OnDragStop", stopRootDrag)
    f.gphBlock:SetScript("OnEnter", showGphTooltip)
    f.gphBlock:SetScript("OnLeave", hideTip)
    f.gphBg = f.gphBlock:CreateTexture(nil, "BACKGROUND")
    f.gphBg:SetAllPoints(f.gphBlock)
    UI.SetColor(f.gphBg, C.void, 0.42)

    f.dot = f.gphBlock:CreateTexture(nil, "ARTWORK")
    f.dot:SetSize(7, 7)
    f.dot:SetPoint("TOPLEFT", 10, -10)
    UI.SetColor(f.dot, C.edge2, 1)

    f.clock = UI.Text(f.gphBlock, 12, C.text2, "num")
    f.clock:SetPoint("LEFT", f.dot, "RIGHT", 7, 0)

    f.bagWarn = UI.Text(f.gphBlock, 12, C.amber, "strong")
    f.bagWarn:SetPoint("TOPRIGHT", -10, -7)
    f.bagIco = UI.Unsnap(f.gphBlock:CreateTexture(nil, "ARTWORK"))
    f.bagIco:SetSize(12, 12)
    f.bagIco:SetPoint("RIGHT", f.bagWarn, "LEFT", -4, 0)
    ns.Media.SetIcon(f.bagIco, "bag")

    f.gph = UI.Text(f.gphBlock, 24, C.gold, "num")
    f.gph:SetPoint("TOPLEFT", 10, -26)

    f.totalVal = UI.Text(f.gphBlock, 15, C.text, "num")
    f.totalVal:SetPoint("TOPRIGHT", -10, -27)
    f.totalLbl = UI.Text(f.gphBlock, 12, C.text3, "body")
    f.totalLbl:SetPoint("TOPRIGHT", f.totalVal, "BOTTOMRIGHT", 0, -2)
    f.totalLbl:SetText(L.SESSION_LABEL)

    f.splitFs = UI.Text(f.gphBlock, 12, C.text2, "body")
    f.splitFs:SetPoint("TOPLEFT", 10, -56)

    -- Calm action row: [Start / Pause] + [Neu / Reset]
    f.ctrlBlock = CreateFrame("Frame", nil, f)
    f.ctrlBlock:SetSize(TILE_W - 20, 28)

    f.playBtn = UI.ActionButton(f.ctrlBlock, 170, 28, "play", L.BTN_START, "stone", function()
        confirmResetUntil = 0
        ns.Tracker.TogglePause()
    end)
    f.playBtn:SetPoint("LEFT", 0, 0)
    wireTip(f.playBtn,
        function() return ns.Tracker.GetStats().running and L.BTN_PAUSE or L.BTN_START end,
        function() return ns.Tracker.GetStats().running and L.TIP_PAUSE or L.TIP_START end)

    f.newBtn = UI.ActionButton(f.ctrlBlock, 90, 28, "clear", L.BTN_NEW_SHORT, "stone", handleNewSessionClick)
    f.newBtn:SetPoint("RIGHT", 0, 0)
    wireTip(f.newBtn, L.BTN_NEW_SESSION, function()
        return (ns.Now() < confirmResetUntil) and L.TIP_NEW_CONFIRM or L.TIP_NEW_SESSION
    end)

    -- Shared 26px context bag-action slot (Drop Junk > Disenchant > Open Container; never 2 buttons at once)
    f.deSlot = CreateFrame("Frame", nil, f)
    f.deSlot:SetSize(TILE_W - 20, 26)
    f.deSlot:Hide()

    f.junkBtn = UI.ActionButton(f.deSlot, TILE_W - 20, 26, "clear", "", "stone", function()
        if ns.BagActions and ns.BagActions.DropJunk then
            ns.BagActions.DropJunk()
        end
    end)
    f.junkBtn:SetPoint("TOPLEFT", f.deSlot, "TOPLEFT", 0, 0)
    f.junkBtn:SetPalette({ 0.22, 0.14, 0.06 }, { 0.30, 0.19, 0.08 }, C.amber, C.gold, C.gold, C.amber, 0.85)
    f.junkBtn:HookScript("OnEnter", function(self)
        if ns.BagActions and ns.BagActions.ShowJunkTooltip then
            ns.BagActions.ShowJunkTooltip(self)
        end
    end)
    f.junkBtn:HookScript("OnLeave", hideTip)
    f.junkBtn:Hide()

    -- Instance Run Timer & PB row (only when inside instance)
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
    f.runIco = UI.Unsnap(f.runBlock:CreateTexture(nil, "ARTWORK"))
    f.runIco:SetSize(12, 12)
    f.runIco:SetPoint("TOPLEFT", 2, -9)
    ns.Media.SetIcon(f.runIco, "dungeon")
    f.runIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    f.runLeft = UI.Text(f.runBlock, 12, C.text, "strong")
    f.runLeft:SetPoint("LEFT", f.runIco, "RIGHT", 6, 0)
    f.runLeft:SetWidth(132)
    f.runLeft:SetJustifyH("LEFT")
    f.runLeft:SetWordWrap(false)
    f.runRight = UI.Text(f.runBlock, 12, C.okText, "num")
    f.runRight:SetPoint("TOPRIGHT", -2, -8)

    -- Smart Instance Lockouts + calm icon Reset button
    f.lockBlock = CreateFrame("Frame", nil, f)
    f.lockBlock:SetWidth(TILE_W - 20)
    f.lockLine = f.lockBlock:CreateTexture(nil, "ARTWORK")
    f.lockLine:SetPoint("TOPLEFT", 0, 0)
    f.lockLine:SetPoint("TOPRIGHT", 0, 0)
    f.lockLine:SetHeight(1)
    UI.SetColor(f.lockLine, C.edge, 0.50)

    f.lockTitle = UI.Text(f.lockBlock, 12, C.text2, "strong")
    f.lockTitle:SetPoint("TOPLEFT", 2, -8)
    f.lockMeta = UI.Text(f.lockBlock, 12, C.text3, "num")
    f.lockMeta:SetPoint("TOPRIGHT", -2, -8)

    f.pips = {}
    for i = 1, CAP do
        local track = CreateFrame("Frame", nil, f.lockBlock)
        track:SetSize(28, 9)
        track:SetPoint("TOPLEFT", 2 + (i - 1) * 32, -30)
        local bg = track:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(track)
        UI.SetColor(bg, C.void, 0.95)
        UI.Border(track, C.edge2, 0.70)
        local fill = track:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", -1, 1)
        f.pips[i] = fill
    end

    -- 104px: fits the capped countdown label ("Warte 07:30" / "Wait 59:59") inside the tile
    f.resetBtn = UI.ActionButton(f.lockBlock, 104, 24, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    f.resetBtn:SetPoint("TOPRIGHT", 0, -23)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)

    -- Optional short Loot Ticker
    f.lootBlock = CreateFrame("Frame", nil, f)
    f.lootBlock:SetWidth(TILE_W - 20)
    f.lootLine = f.lootBlock:CreateTexture(nil, "ARTWORK")
    f.lootLine:SetPoint("TOPLEFT", 0, 0)
    f.lootLine:SetPoint("TOPRIGHT", 0, 0)
    f.lootLine:SetHeight(1)
    UI.SetColor(f.lootLine, C.edge, 0.50)

    f.lootRows = {}
    for i = 1, 5 do
        local r = CreateFrame("Frame", nil, f.lootBlock)
        r:SetSize(TILE_W - 20, 20)
        r:SetPoint("TOPLEFT", 0, -8 - (i - 1) * 22)
        r.icon = UI.ItemIcon(r, 16)
        r.icon:SetPoint("LEFT", 0, 0)
        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 7, 0)
        r.name:SetWidth(178)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.val = UI.Text(r, 12, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", 0, 0)
        f.lootRows[i] = r
    end

    return f
end

-- ---------------------------------------------------------------------------
-- Ultra-Micro 1-Line Bar (38px tall, 26x26 logo, borderless ghost icons, zero gap)
-- ---------------------------------------------------------------------------
local function buildMicro(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(38)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.sheen = UI.AddSheen(f, 20)
    f.border = UI.Border(f, C.edge, 0.60)

    f.icon = UI.Unsnap(f:CreateTexture(nil, "ARTWORK"))
    f.icon:SetSize(26, 26)
    f.icon:SetPoint("LEFT", f, "LEFT", 8, 0)
    ns.Media.SetTex(f.icon, ns.Media.ICON)

    f.playBtn = UI.IconButton(f, 24, "play", C.okText, C.white, function()
        ns.Tracker.TogglePause()
    end, false)
    f.playBtn:SetPoint("LEFT", f.icon, "RIGHT", 7, 0)
    wireTip(f.playBtn,
        function() return ns.Tracker.GetStats().running and L.BTN_PAUSE or L.BTN_START end,
        function() return ns.Tracker.GetStats().running and L.TIP_PAUSE or L.TIP_START end)

    f.sep1 = UI.VRule(f, 18)
    f.sep1:SetPoint("LEFT", f.playBtn, "RIGHT", 8, 0)

    -- Left-aligned fixed slots eliminate empty dead-space next to the divider while preventing width jitter
    f.gph = UI.Text(f, 14, C.gold, "num")
    f.gph:SetWidth(76)
    f.gph:SetJustifyH("LEFT")

    f.total = UI.Text(f, 13, C.text2, "num")
    f.total:SetWidth(58)
    f.total:SetJustifyH("LEFT")

    f.runFs = UI.Text(f, 12, C.okText, "num")
    f.runFs:SetWidth(54)
    f.runFs:SetJustifyH("LEFT")
    f.runFs:SetWordWrap(false)

    f.bagIco = UI.Unsnap(f:CreateTexture(nil, "ARTWORK"))
    f.bagIco:SetSize(12, 12)
    ns.Media.SetIcon(f.bagIco, "bag")
    f.bagFs = UI.Text(f, 12, C.amber, "strong")
    f.bagFs:SetPoint("LEFT", f.bagIco, "RIGHT", 4, 0)
    f.bagFs:SetWidth(18)
    f.bagFs:SetJustifyH("LEFT")

    f.sepLock = UI.VRule(f, 18)

    f.pipBox = CreateFrame("Frame", nil, f)
    f.pipBox:SetSize(84, 22)
    f.pips = {}
    for i = 1, CAP do
        local track = CreateFrame("Frame", nil, f.pipBox)
        track:SetSize(9, 7)
        track:SetPoint("LEFT", (i - 1) * 11, 0)
        local bg = track:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(track)
        UI.SetColor(bg, C.void, 0.95)
        UI.Border(track, C.edge2, 0.70)
        local fill = track:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", -1, 1)
        f.pips[i] = fill
    end
    f.lockTxt = UI.Text(f.pipBox, 12, C.text2, "num")
    f.lockTxt:SetPoint("LEFT", CAP * 11 + 4, 0)

    f.resetBtn = UI.IconButton(f, 24, "reset", C.emberRim, C.white, function()
        ns.Lockouts.TriggerReset(false)
    end, false)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)

    f.sepEnd = UI.VRule(f, 18)

    -- 3 borderless ghost controls on right: [Expand Tile], [Gear Settings], [× Hide]
    f.swapBtn = UI.IconButton(f, 24, "expand", C.text2, C.white, function()
        HUD.SwapMode()
    end, true)
    wireTip(f.swapBtn, L.MODE_COMPACT, L.TIP_SWAP_TO_COMPACT)

    f.winBtn = UI.IconButton(f, 24, "gear", C.text2, C.white, function()
        if ns.Window then ns.Window.Toggle() end
    end, true)
    wireTip(f.winBtn, ns.TITLE, L.TIP_OPEN_WINDOW)

    f.closeBtn = UI.IconButton(f, 24, "close", C.text3, C.emberRim, function()
        HUD.SetShown(false)
    end, true)
    wireTip(f.closeBtn, ns.TITLE, L.TIP_HIDE_HUD)

    return f
end

-- ---------------------------------------------------------------------------
-- Quiet, high-craft Big-Drop Toast (20g+ default, native AnimationGroup, 0 OnUpdate)
-- ---------------------------------------------------------------------------
local showNextDrop

local function buildDropToast()
    if dropToast or type(CreateFrame) ~= "function" then return end
    local t = CreateFrame("Frame", "HIVEFarmDropToast", UIParent)
    t:SetSize(TOAST_W, 58)
    t:SetPoint("TOP", UIParent, "TOP", 0, -148)
    t:SetFrameStrata("HIGH")
    t:EnableMouse(false)
    t:Hide()

    t.keyline = UI.OuterKeyline(t, 0.85)
    t.bg = t:CreateTexture(nil, "BACKGROUND")
    t.bg:SetAllPoints(t)
    UI.SetColor(t.bg, C.night, 0.96)
    t.sheen = UI.AddSheen(t, 26)
    t.border = UI.Border(t, C.gold, 0.72)

    t.edge = t:CreateTexture(nil, "ARTWORK")
    t.edge:SetPoint("TOPLEFT", 1, -1)
    t.edge:SetPoint("BOTTOMLEFT", 1, 1)
    t.edge:SetWidth(3)
    UI.SetColor(t.edge, C.gold, 1)

    t.iconBox = CreateFrame("Frame", nil, t)
    t.iconBox:SetSize(38, 38)
    t.iconBox:SetPoint("LEFT", 12, 0)
    t.iconBorder = UI.Border(t.iconBox, C.gold, 0.90)
    t.icon = UI.Unsnap(t.iconBox:CreateTexture(nil, "ARTWORK"))
    t.icon:SetPoint("TOPLEFT", 1, -1)
    t.icon:SetPoint("BOTTOMRIGHT", -1, 1)

    t.kicker = UI.Text(t, 12, C.gold, "caps")
    t.kicker:SetPoint("TOPLEFT", t.iconBox, "TOPRIGHT", 11, -1)

    t.name = UI.Text(t, 14, C.text, "strong")
    t.name:SetPoint("BOTTOMLEFT", t.iconBox, "BOTTOMRIGHT", 11, 1)
    t.name:SetWidth(200)
    t.name:SetJustifyH("LEFT")
    t.name:SetWordWrap(false)

    t.val = UI.Text(t, 17, C.gold, "num")
    t.val:SetPoint("RIGHT", -12, 0)

    if t.CreateAnimationGroup then
        local ag = t:CreateAnimationGroup()
        local fadeIn = ag:CreateAnimation("Alpha")
        fadeIn:SetFromAlpha(0)
        fadeIn:SetToAlpha(1)
        fadeIn:SetDuration(0.22)
        fadeIn:SetOrder(1)

        local hold = ag:CreateAnimation("Alpha")
        hold:SetFromAlpha(1)
        hold:SetToAlpha(1)
        hold:SetDuration(3.8)
        hold:SetOrder(2)

        local fadeOut = ag:CreateAnimation("Alpha")
        fadeOut:SetFromAlpha(1)
        fadeOut:SetToAlpha(0)
        fadeOut:SetDuration(0.45)
        fadeOut:SetOrder(3)

        ag:SetScript("OnFinished", function()
            t:Hide()
            dropShowing = false
            showNextDrop()
        end)
        t.anim = ag
    end

    dropToast = t
end

showNextDrop = function()
    if dropShowing or #dropQueue == 0 then return end
    if not dropToast then buildDropToast() end
    if not dropToast then
        dropQueue = {}
        return
    end
    local entry = table.remove(dropQueue, 1)
    local L = ns.L
    local t = dropToast
    if entry.kind == "notice" then
        local ac = entry.accentColor or C.ok
        local tc = entry.titleColor or C.text
        t.border:SetColor(ac, 0.72)
        UI.SetColor(t.edge, ac, 1)
        ns.Media.SetTex(t.icon, entry.icon or (ns.Media and ns.Media.ICON) or 134400)
        t.icon:SetTexCoord(0, 1, 0, 1)
        t.icon:SetVertexColor(1, 1, 1, 1)
        t.iconBorder:SetColor(ac, 0.90)
        t.kicker:SetText(ns.Upper(entry.kicker or ns.TITLE))
        t.kicker:SetTextColor(ac[1], ac[2], ac[3], 1)
        t.name:SetText(entry.title or "")
        t.name:SetTextColor(tc[1], tc[2], tc[3], 1)
        t.val:SetText(entry.rightText or "")
        t.val:SetTextColor(ac[1], ac[2], ac[3], 1)
    else
        local qr, qg, qb = UI.QualityTextColor(entry.quality)
        t.border:SetColor(C.gold, 0.72)
        UI.SetColor(t.edge, C.gold, 1)
        ns.Media.SetTex(t.icon, entry.icon or 134400)
        t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t.icon:SetVertexColor(1, 1, 1, 1)
        t.iconBorder:SetColor({ qr, qg, qb }, 0.90)
        -- Plain-language value basis instead of internal source codes (ATR/TSM/VND/DE)
        local src = entry.source
        local basis = (src == "VND" and L.TOAST_SRC_VENDOR) or (src == "DE" and L.TOAST_SRC_DE)
            or (src and L.TOAST_SRC_AH) or nil
        t.kicker:SetText(ns.Upper(L.BIG_DROP_TITLE) .. (basis and (" · " .. ns.Upper(basis)) or ""))
        t.kicker:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
        local qtyStr = (entry.qty and entry.qty > 1) and (" x" .. entry.qty) or ""
        t.name:SetText((entry.name or "Item") .. qtyStr)
        t.name:SetTextColor(qr, qg, qb, 1)
        t.val:SetText(ns.FormatGold(entry.totalValue or 0, true))
        t.val:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    end

    -- Name uses all space left of the value (no early "..." cut-off)
    local vw = t.val.GetStringWidth and t.val:GetStringWidth() or 0
    if not ns.PlainNum(vw) or vw <= 0 then vw = 60 end
    t.name:SetWidth(math.max(120, TOAST_W - 12 - 38 - 11 - math.ceil(vw) - 12 - 12))

    dropShowing = true
    t:SetAlpha(1)
    t:Show()
    if entry.sound ~= false and type(PlaySound) == "function" then
        local sid = (type(entry.sound) == "number" and entry.sound)
            or (type(SOUNDKIT) == "table" and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 8959
        pcall(PlaySound, sid)
    end
    if t.anim then
        t.anim:Stop()
        t.anim:Play()
    elseif C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(4.2, function()
            if dropToast then dropToast:Hide() end
            dropShowing = false
            showNextDrop()
        end)
    else
        dropShowing = false
    end
end

function HUD.ShowDropAlert(drop)
    if type(drop) ~= "table" then return end
    if #dropQueue >= 5 then table.remove(dropQueue, 1) end
    dropQueue[#dropQueue + 1] = drop
    showNextDrop()
end

function HUD.ShowNoticeToast(opts)
    if type(opts) ~= "table" then return end
    if #dropQueue >= 5 then table.remove(dropQueue, 1) end
    dropQueue[#dropQueue + 1] = {
        kind = "notice",
        kicker = opts.kicker,
        title = opts.title,
        rightText = opts.rightText,
        accentColor = opts.accentColor,
        titleColor = opts.titleColor,
        icon = opts.icon,
        sound = opts.sound,
    }
    showNextDrop()
end

-- ---------------------------------------------------------------------------
-- Shared styling helpers
-- ---------------------------------------------------------------------------
local function applyFloatingLegibility(frameless)
    if lastFrameless == frameless then return end
    lastFrameless = frameless
    local cf = compactBox
    if cf then
        UI.SetFloatingLegibility(cf.sub, frameless, 12, "caps")
        UI.SetFloatingLegibility(cf.clock, frameless, 12, "num")
        UI.SetFloatingLegibility(cf.bagWarn, frameless, 12, "strong")
        UI.SetFloatingLegibility(cf.gph, frameless, 24, "num")
        UI.SetFloatingLegibility(cf.totalVal, frameless, 15, "num")
        UI.SetFloatingLegibility(cf.totalLbl, frameless, 12, "body")
        UI.SetFloatingLegibility(cf.splitFs, frameless, 12, "body")
        UI.SetFloatingLegibility(cf.runLeft, frameless, 12, "strong")
        UI.SetFloatingLegibility(cf.runRight, frameless, 12, "num")
        UI.SetFloatingLegibility(cf.lockTitle, frameless, 12, "strong")
        UI.SetFloatingLegibility(cf.lockMeta, frameless, 12, "num")
        for i = 1, #cf.lootRows do
            UI.SetFloatingLegibility(cf.lootRows[i].name, frameless, 12, "body")
            UI.SetFloatingLegibility(cf.lootRows[i].val, frameless, 12, "num")
        end
    end
    local mf = microBox
    if mf then
        UI.SetFloatingLegibility(mf.gph, frameless, 14, "num")
        UI.SetFloatingLegibility(mf.total, frameless, 13, "num")
        UI.SetFloatingLegibility(mf.runFs, frameless, 12, "num")
        UI.SetFloatingLegibility(mf.bagFs, frameless, 12, "strong")
        UI.SetFloatingLegibility(mf.lockTxt, frameless, 12, "num")
    end
end

local function updatePips(pips, count)
    local isFull = count >= CAP
    local isWarn = not isFull and count >= CAP - 1
    for i = 1, CAP do
        if i <= count then
            UI.SetColor(pips[i], isFull and C.ember or (isWarn and C.amber or C.gold), 1)
        else
            UI.SetColor(pips[i], C.stone2, 0.55)
        end
    end
end

local function styleCompactButtons(f, stats, confirming)
    local L = ns.L
    if stats.running then
        f.playBtn:SetAction("pause", L.BTN_PAUSE)
        f.playBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.gold, C.text, C.gold, 0.65)
    else
        f.playBtn:SetAction("play", stats.hasData and L.BTN_RESUME or L.BTN_START)
        f.playBtn:SetPalette({ 0.08, 0.19, 0.13 }, { 0.11, 0.25, 0.18 }, C.ok, C.okText, C.okText, C.okText, 0.60)
    end
    if confirming then
        f.newBtn:SetAction("clear", L.BTN_CONFIRM)
        f.newBtn:SetPalette(C.emberSol, C.ember, C.emberRim, C.emberRim, C.white, C.white, 0.90)
    else
        f.newBtn:SetAction("clear", L.BTN_NEW_SHORT)
        f.newBtn:SetPalette(C.stone2, C.stone3, C.edge, C.edge2, C.text2, C.text3, 0.65)
    end
end

local function styleResetButton(btn, isMicro)
    local L = ns.L
    local ok, reason, nextIn = ns.Lockouts.CanReset(false)
    btn:SetSoftDisabled(not ok)
    if isMicro then
        if ok then
            btn:SetPalette({ 0.20, 0.09, 0.12 }, 0.88, C.emberSol, C.emberRim, C.emberRim, C.white, 0.65)
        end
    else
        if not ok and reason == "capped" then
            btn:SetAction("reset", L.RESET_LOCKED:format(ns.FormatDuration(nextIn or 0)))
        else
            btn:SetAction("reset", L.RESET_BTN)
        end
        if ok then
            btn:SetPalette({ 0.19, 0.09, 0.12 }, C.emberSol, C.emberSol, C.emberRim, C.text, C.emberRim, 0.65)
        end
    end
end

local function updateAccentGoalBar(f, cfg, shownTotal)
    local goalGold = tonumber(cfg.goldGoal) or 0
    if goalGold > 0 then
        local goalCopper = goalGold * 10000
        local pct = math.max(0, math.min(1, shownTotal / goalCopper))
        local reached = shownTotal >= goalCopper
        if not cfg.frameless then
            f.accent:Show()
            UI.SetColor(f.accent, C.edge, 0.55)
            local fillW = math.floor((TILE_W - 2) * pct + 0.5)
            if fillW > 0 then
                f.accentFill:SetWidth(fillW)
                UI.SetColor(f.accentFill, reached and C.ok or C.gold, 0.95)
                f.accentFill:Show()
            else
                f.accentFill:Hide()
            end
        else
            f.accent:Hide()
            f.accentFill:Hide()
        end
    else
        f.accent:SetShown(not cfg.frameless)
        UI.SetColor(f.accent, C.ember, 0.90)
        f.accentFill:Hide()
    end
end

local function checkGoldGoalAlert(stats)
    local db = ns.db
    if not db or not db.hud or type(db.session) ~= "table" then return end
    local goalGold = tonumber(db.hud.goldGoal) or 0
    local s = db.session
    if goalGold <= 0 then
        s.goalAlerted = false
        s.goalAlertedGold = 0
        return
    end
    if s.goalAlerted and ns.PlainNum(s.goalAlertedGold) and goalGold > s.goalAlertedGold then
        s.goalAlerted = false
    end
    local useNet = db.prices and (db.prices.deductRepairs or db.prices.deductConsumables)
    local current = useNet and stats.net or stats.gross
    local goalCopper = goalGold * 10000
    if current >= goalCopper and not s.goalAlerted then
        s.goalAlerted = true
        s.goalAlertedGold = goalGold
        local L = ns.L or {}
        HUD.ShowNoticeToast({
            kicker = L.GOLD_GOAL_LABEL or "Gold goal",
            title = L.NOTICE_GOLD_GOAL or "Gold goal reached!",
            rightText = ("%dg"):format(goalGold),
            accentColor = C.ok,
            titleColor = C.gold,
            icon = ns.Media and ns.Media.ICON or nil,
        })
    end
end

-- ---------------------------------------------------------------------------
-- Layout routines (100% non-secure frames -> safe in combat too)
-- ---------------------------------------------------------------------------
local function layoutCompact(stats, run, lockCount, nextFreeIn)
    local cfg = ns.db.hud
    local L = ns.L
    local f = compactBox
    local now = ns.Now()
    local alpha = cfg.frameless and 0 or (cfg.bgAlpha or 0.90)
    local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
    local shownTotal = useNet and stats.net or stats.gross

    UI.SetColor(f.bg, C.night, alpha)
    f.keyline:SetShown(not cfg.frameless and alpha >= 0.25)
    f.sheen:SetShown(not cfg.frameless and alpha >= 0.4)
    f.border:SetShown(not cfg.frameless)
    updateAccentGoalBar(f, cfg, shownTotal)
    UI.SetColor(f.headBg, C.void, cfg.frameless and 0 or math.min(0.85, alpha * 0.85))
    f.headRule:SetShown(not cfg.frameless)
    UI.SetColor(f.gphBg, C.void, cfg.frameless and 0 or math.min(0.55, alpha * 0.48))

    if stats.running then
        UI.SetColor(f.dot, C.ok, 1)
        f.clock:SetText(ns.FormatDuration(stats.elapsed, true))
        f.clock:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
    elseif stats.hasData or stats.autoPauseReason then
        UI.SetColor(f.dot, C.amber, 1)
        local pauseLbl = L.PAUSED
        if stats.autoPauseReason == "afk" then
            pauseLbl = L.PAUSED_AFK
        elseif stats.autoPauseReason == "resting" then
            pauseLbl = L.PAUSED_CITY
        end
        f.clock:SetText(ns.FormatDuration(stats.elapsed, true) .. " · " .. pauseLbl)
        f.clock:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
    else
        UI.SetColor(f.dot, C.edge2, 1)
        f.clock:SetText(L.READY)
        f.clock:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end

    local y = 47

    -- Calm GPH & Session well
    f.gphBlock:ClearAllPoints()
    f.gphBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
    local shownGph = useNet and stats.netGph or stats.gph
    f.gph:SetText(ns.FormatGPH(shownGph) .. " " .. L.GPH_SUFFIX)
    if stats.running or stats.hasData then
        f.gph:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    else
        f.gph:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end

    f.totalVal:SetShown(cfg.showSessionTotal)
    f.totalLbl:SetShown(cfg.showSessionTotal)
    if cfg.showSessionTotal then
        f.totalVal:SetText(ns.FormatGold(shownTotal, true))
    end

    local lowBags = ns.PlainNum(stats.freeBagSlots) and stats.freeBagSlots <= 6
    f.bagWarn:SetShown(lowBags)
    f.bagIco:SetShown(lowBags)
    if lowBags then
        f.bagWarn:SetText(L.BAGS_LOW:format(stats.freeBagSlots))
        local c = stats.freeBagSlots <= 2 and C.emberRim or C.amber
        f.bagWarn:SetTextColor(c[1], c[2], c[3], 1)
        f.bagIco:SetVertexColor(c[1], c[2], c[3], 1)
    end

    f.splitFs:SetShown(cfg.showSplit)
    local wellH = 58
    if cfg.showSplit then
        if useNet and (stats.deductedCosts or 0) > 0 then
            f.splitFs:SetText(("%s %s · %s %s"):format(
                L.RAW_GOLD, ns.FormatGold(stats.rawCopper, true),
                L.NET_VALUE, ns.FormatGold(stats.net, true)
            ))
        else
            f.splitFs:SetText(("%s %s · %s %s"):format(
                L.RAW_GOLD, ns.FormatGold(stats.rawCopper, true),
                L.ITEMS_VALUE, ns.FormatGold(stats.itemCopper, true)
            ))
        end
        wellH = 78
    end
    f.gphBlock:SetHeight(wellH)
    y = y + wellH + 8

    -- Action row
    f.ctrlBlock:ClearAllPoints()
    f.ctrlBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
    styleCompactButtons(f, stats, now < confirmResetUntil)
    y = y + 36

    -- Shared 26px context bag action (Prio 1: Drop Junk > Prio 2: Disenchant > Prio 3: Open Container)
    local hudAct = nil
    if not inCombat then
        if ns.BagActions and ns.BagActions.GetHudAction then
            hudAct = ns.BagActions.GetHudAction()
        elseif cfg.showDisenchant then
            local deQ, deGain = ns.Disenchant.GetQueue()
            if #deQ > 0 then
                hudAct = { kind = "disenchant", item = deQ[1], count = #deQ, gain = deGain }
            end
        end
    end
    local showAction = (hudAct ~= nil)
    f.deSlot:SetShown(showAction)
    if showAction then
        f.deSlot:ClearAllPoints()
        f.deSlot:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        y = y + 32
    end

    -- Instance Run Timer & PB row
    local showRun = cfg.showRunTimer and (run.active or run.pbFlash)
    f.runBlock:SetShown(showRun)
    if showRun then
        f.runBlock:ClearAllPoints()
        f.runBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        f.runBlock:SetHeight(28)
        f.runLine:SetShown(not cfg.frameless)
        if run.active then
            -- "12:34  Stratholme" (live time first, instance name dimmed) | "Bestzeit 13:40  -3:10"
            local nm = run.name and ("  |cff" .. UI.Hex(C.text3) .. run.name .. "|r") or ""
            f.runLeft:SetText(ns.FormatDuration(run.elapsed) .. nm)
            f.runLeft:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
            if run.pb then
                local rc = run.pace == "ahead" and C.okText or C.amber
                f.runRight:SetText(("|cff%s%s %s|r  %s"):format(UI.Hex(C.text3), L.PB_LABEL,
                    ns.FormatDuration(run.pb), ns.FormatDelta(run.delta)))
                f.runRight:SetTextColor(rc[1], rc[2], rc[3], 1)
            else
                f.runRight:SetText(L.NO_PB_YET)
                f.runRight:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            end
            -- Long instance names give way to the best-time readout instead of running into it
            local rw = f.runRight.GetStringWidth and f.runRight:GetStringWidth() or 0
            if not ns.PlainNum(rw) or rw <= 0 then rw = 120 end
            f.runLeft:SetWidth(math.max(60, (TILE_W - 20) - 20 - math.ceil(rw) - 12))
        else
            f.runLeft:SetWidth(TILE_W - 44)
            f.runLeft:SetText(L.NEW_PB)
            f.runRight:SetText("")
            f.runLeft:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
        end
        y = y + 30
    end

    -- Smart Instance Lockouts + calm icon Reset button
    local showInst = shouldShowInstances(lockCount, run)
    f.lockBlock:SetShown(showInst)
    if showInst then
        f.lockBlock:ClearAllPoints()
        f.lockBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        f.lockLine:SetShown(not cfg.frameless)
        f.lockTitle:SetText(("%s %d/%d"):format(L.LOCKOUTS_LABEL, lockCount, CAP))
        f.lockMeta:SetText(nextFreeIn and L.NEXT_FREE:format(ns.FormatDuration(nextFreeIn)) or L.ALL_FREE)
        updatePips(f.pips, lockCount)
        f.resetBtn:SetShown(cfg.showResetBtn)
        if cfg.showResetBtn then
            styleResetButton(f.resetBtn, false)
        end
        f.lockBlock:SetHeight(52)
        y = y + 54
    end

    -- Optional short Loot Ticker
    local recent = stats.recent or {}
    local maxRows = math.min(cfg.lootLines or 3, 5)
    local showLoot = cfg.showLootTicker and (#recent > 0)
    f.lootBlock:SetShown(showLoot)
    if showLoot then
        f.lootBlock:ClearAllPoints()
        f.lootBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
        f.lootLine:SetShown(not cfg.frameless)
        local shown = math.min(maxRows, #recent)
        for i = 1, 5 do
            local r = f.lootRows[i]
            if i <= shown then
                local it = recent[i]
                r:Show()
                ns.Media.SetTex(r.icon, it.icon or 134400)
                local qtyStr = (it.qty and it.qty > 1) and (" x" .. it.qty) or ""
                r.name:SetText((it.name or "?") .. qtyStr)
                local qr, qg, qb = UI.QualityTextColor(it.quality)
                r.name:SetTextColor(qr, qg, qb, 1)
                r.val:SetText(ns.FormatGold(it.totalValue or 0, true))
            else
                r:Hide()
            end
        end
        local lootH = 12 + shown * 22
        f.lootBlock:SetHeight(lootH)
        y = y + lootH
    end

    f:SetHeight(y + 4)
    root:SetSize(TILE_W, y + 4)

    if hudAct and hudAct.kind == "junk" then
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
        f.junkBtn:SetAction("clear", L.HUD_DROP_JUNK:format(ns.FormatGold(hudAct.item.totalValue or 0, true)))
        f.junkBtn:Show()
    elseif hudAct and hudAct.kind == "disenchant" then
        f.junkBtn:Hide()
        if deBtn then
            if ns.Disenchant.SyncSecureOverlay(deBtn, f.deSlot, true, "MEDIUM") then
                deBtn:SetLabelText(L.DE_BTN:format(hudAct.count, ns.FormatGold(hudAct.gain, true)))
            end
        end
    elseif hudAct and hudAct.kind == "open" then
        f.junkBtn:Hide()
        if deBtn then
            ns.Disenchant.SyncSecureMacro(deBtn, f.deSlot, true, "MEDIUM", hudAct.spec)
        end
    else
        f.junkBtn:Hide()
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
    end
end

local function layoutMicro(stats, run, lockCount)
    local cfg = ns.db.hud
    local f = microBox
    local alpha = cfg.frameless and 0 or (cfg.bgAlpha or 0.90)

    UI.SetColor(f.bg, C.night, alpha)
    f.keyline:SetShown(not cfg.frameless and alpha >= 0.25)
    f.sheen:SetShown(not cfg.frameless and alpha >= 0.4)
    f.border:SetShown(not cfg.frameless)

    if stats.running then
        f.playBtn:SetIcon("pause")
        f.playBtn:SetPalette(C.stone2, 0.85, C.edge2, C.gold, C.gold, C.white, 0.60)
    else
        f.playBtn:SetIcon("play")
        f.playBtn:SetPalette({ 0.08, 0.19, 0.13 }, 0.95, C.ok, C.okText, C.okText, C.white, 0.60)
    end

    f.sep1:SetShown(not cfg.frameless)

    local x = 80
    local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
    local shownGph = useNet and stats.netGph or stats.gph
    f.gph:SetText(ns.FormatGPH(shownGph) .. "/h")
    if stats.running or stats.hasData then
        f.gph:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    else
        f.gph:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end
    f.gph:ClearAllPoints()
    f.gph:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + 80

    f.total:SetShown(cfg.showSessionTotal)
    if cfg.showSessionTotal then
        local shownTotal = useNet and stats.net or stats.gross
        f.total:SetText(ns.FormatGold(shownTotal, true))
        f.total:ClearAllPoints()
        f.total:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 62
    end

    local showRun = cfg.showRunTimer and run.active
    f.runFs:SetShown(showRun)
    if showRun then
        f.runFs:SetText(ns.FormatDuration(run.elapsed))
        local rc = (run.pb and run.pace == "behind") and C.amber or C.okText
        f.runFs:SetTextColor(rc[1], rc[2], rc[3], 1)
        f.runFs:ClearAllPoints()
        f.runFs:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 58
    end

    local lowBags = ns.PlainNum(stats.freeBagSlots) and stats.freeBagSlots <= 6
    f.bagFs:SetShown(lowBags)
    f.bagIco:SetShown(lowBags)
    if lowBags then
        local bc = stats.freeBagSlots <= 2 and C.emberRim or C.amber
        f.bagFs:SetText(tostring(stats.freeBagSlots))
        f.bagFs:SetTextColor(bc[1], bc[2], bc[3], 1)
        f.bagIco:SetVertexColor(bc[1], bc[2], bc[3], 1)
        f.bagIco:ClearAllPoints()
        f.bagIco:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 38
    end

    local showInst = shouldShowInstances(lockCount, run)
    f.sepLock:SetShown(showInst and not cfg.frameless)
    f.pipBox:SetShown(showInst)
    if showInst then
        f.sepLock:ClearAllPoints()
        f.sepLock:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 10
        updatePips(f.pips, lockCount)
        f.lockTxt:SetText(("%d/%d"):format(lockCount, CAP))
        f.pipBox:ClearAllPoints()
        f.pipBox:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 88
    end

    local showReset = showInst and cfg.showResetBtn
    f.resetBtn:SetShown(showReset)
    if showReset then
        styleResetButton(f.resetBtn, true)
        f.resetBtn:ClearAllPoints()
        f.resetBtn:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 28
    end

    f.sepEnd:SetShown(not cfg.frameless)
    f.sepEnd:ClearAllPoints()
    f.sepEnd:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + 8

    f.swapBtn:ClearAllPoints()
    f.swapBtn:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + 26

    f.winBtn:ClearAllPoints()
    f.winBtn:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + 26

    f.closeBtn:ClearAllPoints()
    f.closeBtn:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + 30

    f:SetWidth(x)
    root:SetSize(x, 38)
    if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
end

function HUD.ApplyCombatMouse()
    if not root or not ns.db then return end
    local pass = inCombat and ns.db.hud.clickThroughCombat
    local on = not pass
    root:EnableMouse(on)
    if compactBox then
        compactBox.closeBtn:EnableMouse(on)
        compactBox.winBtn:EnableMouse(on)
        compactBox.swapBtn:EnableMouse(on)
        compactBox.playBtn:EnableMouse(on)
        compactBox.newBtn:EnableMouse(on)
        compactBox.resetBtn:EnableMouse(on)
        compactBox.gphBlock:EnableMouse(on)
        compactBox.runBlock:EnableMouse(on)
        if compactBox.junkBtn then compactBox.junkBtn:EnableMouse(on) end
    end
    if microBox then
        microBox.playBtn:EnableMouse(on)
        microBox.resetBtn:EnableMouse(on)
        microBox.swapBtn:EnableMouse(on)
        microBox.winBtn:EnableMouse(on)
        microBox.closeBtn:EnableMouse(on)
    end
end

function HUD.Refresh()
    if not built or not ns.db then return end
    local cfg = ns.db.hud
    local stats = ns.Tracker.GetStats()
    checkGoldGoalAlert(stats)
    root:SetShown(cfg.shown and true or false)
    if not cfg.shown then
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
        return
    end

    root:SetScale(cfg.scale or 1.0)
    applyFloatingLegibility(cfg.frameless and true or false)
    HUD.ApplyCombatMouse()

    local run = ns.Tracker.GetRunState()
    local _, lockCount, _, nextFreeIn = ns.Lockouts.GetSlots()

    local isMicro = (cfg.mode == "micro")
    microBox:SetShown(isMicro)
    compactBox:SetShown(not isMicro)

    if isMicro then
        layoutMicro(stats, run, lockCount)
    else
        layoutCompact(stats, run, lockCount, nextFreeIn)
    end
end

function HUD.SetShown(shown)
    if not ns.db then return end
    ns.db.hud.shown = shown and true or false
    HUD.Refresh()
    ns.Emit("HUD_CHANGED")
end

function HUD.Toggle()
    if not ns.db then return end
    HUD.SetShown(not ns.db.hud.shown)
end

function HUD.SetMode(mode)
    if not ns.db then return end
    if mode ~= "compact" and mode ~= "micro" then return end
    ns.db.hud.mode = mode
    HUD.Refresh()
    ns.Emit("HUD_CHANGED")
end

function HUD.SwapMode()
    if not ns.db then return end
    HUD.SetMode(ns.db.hud.mode == "micro" and "compact" or "micro")
end

function HUD.GetJunkButton()
    return compactBox and compactBox.junkBtn or nil
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local cfg = ns.db.hud
    root = CreateFrame("Frame", "HIVEFarmHUD", UIParent)
    root:SetFrameStrata("MEDIUM")
    root:SetPoint(cfg.point or "RIGHT", UIParent, cfg.relPoint or "RIGHT", cfg.x or -36, cfg.y or 40)

    UI.MakeDraggable(root, function()
        return ns.db and ns.db.hud.locked
    end, function(pt, relPt, x, y)
        if not ns.db then return end
        ns.db.hud.point, ns.db.hud.relPoint, ns.db.hud.x, ns.db.hud.y = pt, relPt, x, y
        HUD.Refresh()
    end, function()
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
    end)

    compactBox = buildCompact(root)
    microBox = buildMicro(root)
    deBtn = ns.Disenchant.CreateSecureButton("HIVEFarmHUDDisenchantBtn", TILE_W - 20, 26)
    buildDropToast()
    built = true

    -- True zero-allocation idle ticker: checks raw flags BEFORE creating any tables
    if C_Timer and type(C_Timer.NewTicker) == "function" then
        C_Timer.NewTicker(1, function()
            local db = ns.db
            if not db then return end
            local s = db.session
            local locks = db.lockouts
            local running = (type(s) == "table" and s.running == true)
            local hasRun = (type(db.run) == "table")
            local hasLocks = (type(locks) == "table" and #locks > 0)
            local hasPB = (ns.Tracker and ns.Tracker.HasPBFlash and ns.Tracker.HasPBFlash()) or false
            local hasConfirm = (confirmResetUntil > 0)
            if not (running or hasRun or hasLocks or hasPB or hasConfirm) then
                return
            end
            if hasConfirm and ns.Now() >= confirmResetUntil then
                confirmResetUntil = 0
            end
            if db.hud.shown then HUD.Refresh() end
            if ns.Window and ns.Window.Refresh then ns.Window.Refresh() end
        end)
    end

    HUD.Refresh()
end

ns.On("LOGIN_UI", function()
    build()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        inCombat = true
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        inCombat = false
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
end)

ns.On("TRACKER_UPDATED", function() HUD.Refresh() end)
ns.On("LOCKOUTS_CHANGED", function() HUD.Refresh() end)
ns.On("DISENCHANT_UPDATED", function() HUD.Refresh() end)
ns.On("BAG_ACTIONS_UPDATED", function() HUD.Refresh() end)
ns.On("HUD_CHANGED", function() HUD.Refresh() end)
ns.On("PRICES_UPDATED", function() HUD.Refresh() end)
ns.On("BIG_DROP", function(drop) HUD.ShowDropAlert(drop) end)
ns.On("LOCKOUT_SLOT_FREED", function(count, cap)
    local L = ns.L or {}
    HUD.ShowNoticeToast({
        kicker = L.LOCKOUTS_LABEL or "Instances",
        title = L.NOTICE_SLOT_FREED or "Instance slot free",
        rightText = ("%d/%d"):format(count or 0, cap or CAP),
        accentColor = C.ok,
        titleColor = C.okText,
        icon = ns.Media and ns.Media.ICON or nil,
    })
end)
