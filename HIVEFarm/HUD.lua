-- HUD.lua: Active farming HUD with Compact Tile (default) and 1-click swap to Ultra-Micro 1-line bar.
-- Highly customizable (scale, opacity, frameless, toggleable modules, click-through in combat) with zero bloat.
local _, ns = ...

local HUD = {}
ns.HUD = HUD

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5

local root, compactBox, microBox
local built = false
local inCombat = false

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

local function createMiniIconBtn(parent, size, text, tipFn, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    UI.SetColor(b.bg, C.stone2, 0.8)
    b.border = UI.Border(b, C.edge2, 1)
    b.fs = UI.Text(b, 11, C.text2, true)
    b.fs:SetPoint("CENTER", 0, 0)
    b.fs:SetText(text)
    b:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone3, 1)
        self.border:SetColor(C.emberRim, 1)
        self.fs:SetTextColor(1, 1, 1, 1)
        if tipFn then tipFn(self) end
    end)
    b:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.stone2, 0.8)
        self.border:SetColor(C.edge2, 1)
        self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        hideTip()
    end)
    b:SetScript("OnClick", function(self, btn) onClick(self, btn) end)
    return b
end

local function buildCompact(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetWidth(248)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.border = UI.Border(f, C.edge, 1)
    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    f.accent:SetHeight(2)
    UI.SetColor(f.accent, C.ember, 1)

    -- Header bar (28px)
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -2)
    f.head:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -2)
    f.head:SetHeight(26)
    f.headBg = f.head:CreateTexture(nil, "BACKGROUND")
    f.headBg:SetAllPoints(f.head)
    UI.SetColor(f.headBg, C.void, 0.92)

    f.icon = f.head:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(14, 14)
    f.icon:SetPoint("LEFT", f.head, "LEFT", 8, 0)
    f.icon:SetTexture(ns.Media.ICON)

    f.title = UI.Text(f.head, 11, C.text, true)
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
    f.title:SetText("HIVE FARM")

    -- Clickable clock/pause pill
    f.clockBtn = CreateFrame("Button", nil, f.head)
    f.clockBtn:SetHeight(20)
    f.clockBtn:SetWidth(76)
    f.clockBtn:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
    f.dot = f.clockBtn:CreateTexture(nil, "ARTWORK")
    f.dot:SetSize(6, 6)
    f.dot:SetPoint("LEFT", f.clockBtn, "LEFT", 0, 0)
    UI.SetColor(f.dot, C.ok, 1)
    f.clock = UI.Text(f.clockBtn, 11, C.text3, true)
    f.clock:SetPoint("LEFT", f.dot, "RIGHT", 4, 0)
    f.clockBtn:SetScript("OnClick", function() ns.Tracker.TogglePause() end)
    f.clockBtn:SetScript("OnEnter", function(self) showTip(self, L.SESSION_LABEL, L.TIP_PAUSE) end)
    f.clockBtn:SetScript("OnLeave", hideTip)

    -- Quick buttons: [≡] Window & [–] Swap to Micro
    f.winBtn = createMiniIconBtn(f.head, 18, "=", function(self)
        showTip(self, ns.TITLE, L.TIP_OPEN_WINDOW)
    end, function()
        if ns.Window then ns.Window.Toggle() end
    end)
    f.winBtn:SetPoint("RIGHT", f.head, "RIGHT", -6, 0)

    f.swapBtn = createMiniIconBtn(f.head, 18, "-", function(self)
        showTip(self, L.MODE_MICRO, L.TIP_SWAP_TO_MICRO)
    end, function()
        HUD.SwapMode()
    end)
    f.swapBtn:SetPoint("RIGHT", f.winBtn, "LEFT", -4, 0)

    -- GPH & Total block
    f.gphBlock = CreateFrame("Frame", nil, f)
    f.gphBlock:SetWidth(248)
    f.gph = UI.Text(f.gphBlock, 21, C.gold, true)
    f.gph:SetPoint("TOPLEFT", f.gphBlock, "TOPLEFT", 10, -8)

    f.totalVal = UI.Text(f.gphBlock, 13, C.text, true)
    f.totalVal:SetPoint("TOPRIGHT", f.gphBlock, "TOPRIGHT", -10, -8)
    f.totalLbl = UI.Text(f.gphBlock, 10, C.text3)
    f.totalLbl:SetPoint("TOPRIGHT", f.totalVal, "BOTTOMRIGHT", 0, -1)
    f.totalLbl:SetText(L.SESSION_LABEL)

    f.splitFs = UI.Text(f.gphBlock, 11, C.text2)
    f.splitFs:SetPoint("TOPLEFT", f.gph, "BOTTOMLEFT", 0, -4)
    f.bagWarn = UI.Text(f.gphBlock, 11, C.amber, true)
    f.bagWarn:SetPoint("TOPRIGHT", f.gphBlock, "TOPRIGHT", -10, -34)

    -- Instance Run Timer & PB block (hidden outside instances)
    f.runBlock = CreateFrame("Frame", nil, f)
    f.runBlock:SetWidth(248)
    f.runLine = f.runBlock:CreateTexture(nil, "ARTWORK")
    f.runLine:SetPoint("TOPLEFT", 10, 0)
    f.runLine:SetPoint("TOPRIGHT", -10, 0)
    f.runLine:SetHeight(1)
    UI.SetColor(f.runLine, C.edge, 0.85)
    f.runLeft = UI.Text(f.runBlock, 12, C.text, true)
    f.runLeft:SetPoint("TOPLEFT", 10, -6)
    f.runRight = UI.Text(f.runBlock, 11, C.okText, true)
    f.runRight:SetPoint("TOPRIGHT", -10, -7)

    -- Lockouts & 1-Click Reset block
    f.lockBlock = CreateFrame("Frame", nil, f)
    f.lockBlock:SetWidth(248)
    f.lockLine = f.lockBlock:CreateTexture(nil, "ARTWORK")
    f.lockLine:SetPoint("TOPLEFT", 10, 0)
    f.lockLine:SetPoint("TOPRIGHT", -10, 0)
    f.lockLine:SetHeight(1)
    UI.SetColor(f.lockLine, C.edge, 0.85)

    f.lockTitle = UI.Text(f.lockBlock, 10, C.text3, true)
    f.lockTitle:SetPoint("TOPLEFT", 10, -7)
    f.lockMeta = UI.Text(f.lockBlock, 10, C.text2)
    f.lockMeta:SetPoint("TOPRIGHT", -10, -7)

    f.pips = {}
    local pipW = math.floor((228 - (CAP - 1) * 4) / CAP)
    for i = 1, CAP do
        local p = f.lockBlock:CreateTexture(nil, "ARTWORK")
        p:SetSize(pipW, 7)
        p:SetPoint("TOPLEFT", 10 + (i - 1) * (pipW + 4), -22)
        UI.SetColor(p, C.stone3, 1)
        f.pips[i] = p
    end

    f.resetBtn = UI.Button(f.lockBlock, 228, 24, L.RESET_BTN, "ember", function()
        ns.Lockouts.TriggerReset(false)
    end)
    f.resetBtn:SetPoint("TOPLEFT", 10, -35)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)

    -- Optional short Loot Ticker
    f.lootBlock = CreateFrame("Frame", nil, f)
    f.lootBlock:SetWidth(248)
    f.lootLine = f.lootBlock:CreateTexture(nil, "ARTWORK")
    f.lootLine:SetPoint("TOPLEFT", 10, 0)
    f.lootLine:SetPoint("TOPRIGHT", -10, 0)
    f.lootLine:SetHeight(1)
    UI.SetColor(f.lootLine, C.edge, 0.85)

    f.lootRows = {}
    for i = 1, 5 do
        local r = CreateFrame("Frame", nil, f.lootBlock)
        r:SetSize(228, 18)
        r:SetPoint("TOPLEFT", 10, -6 - (i - 1) * 20)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16)
        r.icon:SetPoint("LEFT", 0, 0)
        r.name = UI.Text(r, 11, C.text)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetWidth(148)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.val = UI.Text(r, 11, C.goldCoin, true)
        r.val:SetPoint("RIGHT", 0, 0)
        f.lootRows[i] = r
    end

    return f
end

local function buildMicro(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(28)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.border = UI.Border(f, C.edge, 1)

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(14, 14)
    f.icon:SetPoint("LEFT", f, "LEFT", 7, 0)
    f.icon:SetTexture(ns.Media.ICON)

    f.pauseBtn = CreateFrame("Button", nil, f)
    f.pauseBtn:SetSize(12, 20)
    f.pauseBtn:SetPoint("LEFT", f.icon, "RIGHT", 4, 0)
    f.dot = f.pauseBtn:CreateTexture(nil, "ARTWORK")
    f.dot:SetSize(6, 6)
    f.dot:SetPoint("CENTER", 0, 0)
    UI.SetColor(f.dot, C.ok, 1)
    f.pauseBtn:SetScript("OnClick", function() ns.Tracker.TogglePause() end)
    f.pauseBtn:SetScript("OnEnter", function(self) showTip(self, L.SESSION_LABEL, L.TIP_PAUSE) end)
    f.pauseBtn:SetScript("OnLeave", hideTip)

    f.gph = UI.Text(f, 13, C.gold, true)
    f.total = UI.Text(f, 12, C.text2, true)
    f.runFs = UI.Text(f, 11, C.okText, true)
    f.bagFs = UI.Text(f, 11, C.amber, true)

    f.pipBox = CreateFrame("Frame", nil, f)
    f.pipBox:SetSize(74, 16)
    f.pips = {}
    for i = 1, CAP do
        local p = f.pipBox:CreateTexture(nil, "ARTWORK")
        p:SetSize(8, 5)
        p:SetPoint("LEFT", (i - 1) * 10, 0)
        f.pips[i] = p
    end
    f.lockTxt = UI.Text(f.pipBox, 11, C.text2, true)
    f.lockTxt:SetPoint("LEFT", CAP * 10 + 2, 0)

    f.resetBtn = UI.Button(f, 28, 18, L.RESET_SHORT, "ember", function()
        ns.Lockouts.TriggerReset(false)
    end)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)

    f.swapBtn = createMiniIconBtn(f, 18, "+", function(self)
        showTip(self, L.MODE_COMPACT, L.TIP_SWAP_TO_COMPACT)
    end, function()
        HUD.SwapMode()
    end)

    return f
end

local function updatePips(pips, count)
    local isFull = count >= CAP
    local isWarn = not isFull and count >= CAP - 1
    for i = 1, CAP do
        if i <= count then
            UI.SetColor(pips[i], isFull and C.ember or (isWarn and C.amber or C.gold), 1)
        else
            UI.SetColor(pips[i], C.stone3, 0.9)
        end
    end
end

local function updateResetButton(btn, isMicro)
    local L = ns.L
    local ok, reason, nextIn = ns.Lockouts.CanReset(false)
    btn:SetSoftDisabled(not ok)
    if isMicro then
        btn:SetLabel((not ok and reason == "capped") and "5/5" or L.RESET_SHORT)
    else
        if not ok and reason == "capped" then
            btn:SetLabel(L.RESET_LOCKED:format(ns.FormatDuration(nextIn or 0)))
        else
            btn:SetLabel(L.RESET_BTN)
        end
    end
end

local function layoutCompact(stats, run, lockCount, nextFreeIn)
    local cfg = ns.db.hud
    local L = ns.L
    local f = compactBox
    local alpha = cfg.frameless and 0 or (cfg.bgAlpha or 0.88)

    UI.SetColor(f.bg, C.night, alpha)
    f.border:SetShown(not cfg.frameless)
    f.accent:SetShown(not cfg.frameless)
    UI.SetColor(f.headBg, C.void, cfg.frameless and 0 or math.min(1, alpha + 0.06))

    UI.SetColor(f.dot, stats.paused and C.amber or C.ok, 1)
    f.clock:SetText(stats.paused and L.PAUSED or ns.FormatDuration(stats.elapsed, true))
    if stats.paused then
        f.clock:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
    else
        f.clock:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end

    local y = 28

    -- GPH & Total block
    f.gphBlock:ClearAllPoints()
    f.gphBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    local shownGph = ns.db.prices.deductRepairs and stats.netGph or stats.gph
    f.gph:SetText(ns.FormatGold(shownGph, true) .. " " .. L.GPH_SUFFIX)

    f.totalVal:SetShown(cfg.showSessionTotal)
    f.totalLbl:SetShown(cfg.showSessionTotal)
    if cfg.showSessionTotal then
        local shownTotal = ns.db.prices.deductRepairs and stats.net or stats.gross
        f.totalVal:SetText(ns.FormatGold(shownTotal, true))
    end

    local lowBags = ns.PlainNum(stats.freeBagSlots) and stats.freeBagSlots <= 6
    f.bagWarn:SetShown(lowBags)
    if lowBags then
        f.bagWarn:SetText(L.BAGS_LOW:format(stats.freeBagSlots))
        local c = stats.freeBagSlots <= 2 and C.emberRim or C.amber
        f.bagWarn:SetTextColor(c[1], c[2], c[3], 1)
    end

    f.splitFs:SetShown(cfg.showSplit)
    local gphH = 38
    if cfg.showSplit then
        if ns.db.prices.deductRepairs and (stats.repairCopper or 0) > 0 then
            f.splitFs:SetText(("%s %s · %s %s · %s %s"):format(
                L.RAW_GOLD, ns.FormatGold(stats.rawCopper, true),
                L.ITEMS_VALUE, ns.FormatGold(stats.itemCopper, true),
                L.NET_VALUE, ns.FormatGold(stats.net, true)
            ))
        else
            f.splitFs:SetText(("%s %s · %s %s"):format(
                L.RAW_GOLD, ns.FormatGold(stats.rawCopper, true),
                L.ITEMS_VALUE, ns.FormatGold(stats.itemCopper, true)
            ))
        end
        gphH = 54
    elseif lowBags then
        gphH = 52
    end
    f.gphBlock:SetHeight(gphH)
    y = y + gphH

    -- Run Timer & PB block (only shown in instance or during PB flash)
    local showRun = cfg.showRunTimer and (run.active or run.pbFlash)
    f.runBlock:SetShown(showRun)
    if showRun then
        f.runBlock:ClearAllPoints()
        f.runBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
        f.runBlock:SetHeight(26)
        f.runLine:SetShown(not cfg.frameless)
        if run.active then
            f.runLeft:SetText(("%s %s"):format(L.RUN_LABEL, ns.FormatDuration(run.elapsed)))
            if run.pb then
                f.runRight:SetText(("%s %s (%s)"):format(L.PB_LABEL, ns.FormatDuration(run.pb), ns.FormatDelta(run.delta)))
                local rc = run.pace == "ahead" and C.okText or C.amber
                f.runRight:SetTextColor(rc[1], rc[2], rc[3], 1)
            else
                f.runRight:SetText(L.NO_PB_YET)
                f.runRight:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            end
        else
            f.runLeft:SetText(L.NEW_PB)
            f.runRight:SetText("")
            f.runLeft:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
        end
        if run.active then
            f.runLeft:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
        end
        y = y + 26
    end

    -- Lockouts & Reset block
    local showLockSection = cfg.showLockouts or cfg.showResetBtn
    f.lockBlock:SetShown(showLockSection)
    if showLockSection then
        f.lockBlock:ClearAllPoints()
        f.lockBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
        f.lockLine:SetShown(not cfg.frameless)
        f.lockTitle:SetShown(cfg.showLockouts)
        f.lockMeta:SetShown(cfg.showLockouts)
        for i = 1, CAP do f.pips[i]:SetShown(cfg.showLockouts) end

        local innerY = 6
        if cfg.showLockouts then
            f.lockTitle:SetText(("%s %d/%d"):format(ns.Upper(L.LOCKOUTS_LABEL), lockCount, CAP))
            f.lockMeta:SetText(nextFreeIn and L.NEXT_FREE:format(ns.FormatDuration(nextFreeIn)) or L.ALL_FREE)
            updatePips(f.pips, lockCount)
            innerY = 34
        end
        f.resetBtn:SetShown(cfg.showResetBtn)
        if cfg.showResetBtn then
            f.resetBtn:ClearAllPoints()
            f.resetBtn:SetPoint("TOPLEFT", f.lockBlock, "TOPLEFT", 10, -innerY)
            updateResetButton(f.resetBtn, false)
            innerY = innerY + 32
        else
            innerY = innerY + 4
        end
        f.lockBlock:SetHeight(innerY)
        y = y + innerY
    end

    -- Optional short Loot Ticker
    local recent = stats.recent or {}
    local maxRows = math.min(cfg.lootLines or 3, 5)
    local showLoot = cfg.showLootTicker and (#recent > 0)
    f.lootBlock:SetShown(showLoot)
    if showLoot then
        f.lootBlock:ClearAllPoints()
        f.lootBlock:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
        f.lootLine:SetShown(not cfg.frameless)
        local shown = math.min(maxRows, #recent)
        for i = 1, 5 do
            local r = f.lootRows[i]
            if i <= shown then
                local it = recent[i]
                r:Show()
                r.icon:SetTexture(it.icon or 134400)
                local qtyStr = (it.qty and it.qty > 1) and (" x" .. it.qty) or ""
                r.name:SetText((it.name or "?") .. qtyStr)
                local qr, qg, qb = UI.QualityColor(it.quality)
                r.name:SetTextColor(qr, qg, qb, 1)
                r.val:SetText(ns.FormatGold(it.totalValue or 0, true))
            else
                r:Hide()
            end
        end
        local lootH = 10 + shown * 20
        f.lootBlock:SetHeight(lootH)
        y = y + lootH
    end

    f:SetHeight(y + 4)
    root:SetSize(248, y + 4)
end

local function layoutMicro(stats, run, lockCount)
    local cfg = ns.db.hud
    local f = microBox
    local alpha = cfg.frameless and 0 or (cfg.bgAlpha or 0.88)

    UI.SetColor(f.bg, C.night, alpha)
    f.border:SetShown(not cfg.frameless)
    UI.SetColor(f.dot, stats.paused and C.amber or C.ok, 1)

    local x = 39
    local shownGph = ns.db.prices.deductRepairs and stats.netGph or stats.gph
    f.gph:SetText(ns.FormatGold(shownGph, true) .. "/h")
    f.gph:ClearAllPoints()
    f.gph:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + math.max(54, math.ceil(f.gph:GetStringWidth() or 54)) + 8

    f.total:SetShown(cfg.showSessionTotal)
    if cfg.showSessionTotal then
        local shownTotal = ns.db.prices.deductRepairs and stats.net or stats.gross
        f.total:SetText(ns.FormatGold(shownTotal, true))
        f.total:ClearAllPoints()
        f.total:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + math.max(36, math.ceil(f.total:GetStringWidth() or 36)) + 8
    end

    local showRun = cfg.showRunTimer and run.active
    f.runFs:SetShown(showRun)
    if showRun then
        f.runFs:SetText(ns.FormatDuration(run.elapsed))
        local rc = (run.pb and run.pace == "behind") and C.amber or C.okText
        f.runFs:SetTextColor(rc[1], rc[2], rc[3], 1)
        f.runFs:ClearAllPoints()
        f.runFs:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + math.max(34, math.ceil(f.runFs:GetStringWidth() or 34)) + 8
    end

    local lowBags = ns.PlainNum(stats.freeBagSlots) and stats.freeBagSlots <= 6
    f.bagFs:SetShown(lowBags)
    if lowBags then
        f.bagFs:SetText(tostring(stats.freeBagSlots) .. "B")
        f.bagFs:ClearAllPoints()
        f.bagFs:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 22
    end

    f.pipBox:SetShown(cfg.showLockouts)
    if cfg.showLockouts then
        updatePips(f.pips, lockCount)
        f.lockTxt:SetText(("%d/%d"):format(lockCount, CAP))
        f.pipBox:ClearAllPoints()
        f.pipBox:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 76
    end

    f.resetBtn:SetShown(cfg.showResetBtn)
    if cfg.showResetBtn then
        updateResetButton(f.resetBtn, true)
        f.resetBtn:ClearAllPoints()
        f.resetBtn:SetPoint("LEFT", f, "LEFT", x, 0)
        x = x + 32
    end

    f.swapBtn:ClearAllPoints()
    f.swapBtn:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + 24

    f:SetWidth(x)
    root:SetSize(x, 28)
end

function HUD.ApplyCombatMouse()
    if not root or not ns.db then return end
    local pass = inCombat and ns.db.hud.clickThroughCombat
    local on = not pass
    -- Only root owns drag/mouse; compactBox & microBox stay non-mouse so dragging works everywhere
    root:EnableMouse(on)
    if compactBox then
        compactBox.clockBtn:EnableMouse(on)
        compactBox.winBtn:EnableMouse(on)
        compactBox.swapBtn:EnableMouse(on)
        compactBox.resetBtn:EnableMouse(on)
    end
    if microBox then
        microBox.pauseBtn:EnableMouse(on)
        microBox.resetBtn:EnableMouse(on)
        microBox.swapBtn:EnableMouse(on)
    end
end

function HUD.Refresh()
    if not built or not ns.db then return end
    local cfg = ns.db.hud
    root:SetShown(cfg.shown and true or false)
    if not cfg.shown then return end

    root:SetScale(cfg.scale or 1.0)
    HUD.ApplyCombatMouse()

    local stats = ns.Tracker.GetStats()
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
    end)

    compactBox = buildCompact(root)
    microBox = buildMicro(root)
    built = true

    if C_Timer and type(C_Timer.NewTicker) == "function" then
        C_Timer.NewTicker(1, function()
            if ns.db and ns.db.hud.shown then
                HUD.Refresh()
            end
            if ns.Window and ns.Window.Refresh then
                ns.Window.Refresh()
            end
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
ns.On("HUD_CHANGED", function() HUD.Refresh() end)
ns.On("PRICES_UPDATED", function() HUD.Refresh() end)
