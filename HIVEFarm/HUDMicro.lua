local _, ns = ...
local HUD, UI, C = ns.HUD, ns.UI, ns.UI.COLOR
local view = HUD.View
local CAP = view.CAP
local FRAMELESS_META_COL = view.FRAMELESS_META_COL
local MICRO_BASE_W = view.MICRO_BASE_W
local MICRO_MAX_W = view.MICRO_MAX_W
local applyRunIcon = view.applyRunIcon
local clearJunk = view.clearJunk
local clickJunk = view.clickJunk
local getHudAction = view.getHudAction
local hideTip = view.hideTip
local hudCache = view.hudCache
local makePips = view.makePips
local measureTextW = UI.TextWidth
local resetTooltip = view.resetTooltip
local runTimeClass = view.runTimeClass
local runTimeSlotW = view.runTimeSlotW
local shouldShowInstances = view.shouldShowInstances
local showLockoutTooltip = view.showLockoutTooltip
local showPlayTip = view.showPlayTip
local showTip = view.showTip
local startRootDrag = view.startRootDrag
local stopRootDrag = view.stopRootDrag
local styleResetButton = view.styleResetButton
local totalText = view.totalText
local updatePips = view.updatePips
local wireTip = view.wireTip

local MICRO_DOT_COL = { 0.361, 0.408, 0.478 }
function view.buildMicro(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(MICRO_BASE_W, 34)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.sheen = UI.Sheen(f, 31)
    f.border = UI.Border(f, C.edge, 0.60)

    -- Row 1: Logo + Play/Pause | GPH + Session Total | [Expand] [Gear] [×]
    f.row1 = CreateFrame("Frame", nil, f)
    f.row1:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -2)
    f.row1:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -2)
    f.row1:SetHeight(30)

    f.icon = UI.Unsnap(f.row1:CreateTexture(nil, "ARTWORK"))
    f.icon:SetPoint("LEFT", f.row1, "LEFT", 7, 0)

    f.playBtn = UI.IconButton(f.row1, 20, "play", C.okText, C.white, function()
        ns.Tracker.TogglePause()
    end, false)
    f.playBtn:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
    f.playBtn:HookScript("OnEnter", showPlayTip)
    f.playBtn:HookScript("OnLeave", hideTip)

    f.sep1 = UI.VRule(f.row1, 14)
    UI.SetColor(f.sep1, C.edge2, 0.72)
    f.sep1:SetPoint("LEFT", f.playBtn, "RIGHT", 6, 0)

    f.gphHit = CreateFrame("Button", nil, f.row1)
    f.gphHit:SetPoint("TOPLEFT", f.sep1, "RIGHT", 4, 10)
    f.gphHit:SetHeight(24)
    f.gphHit:EnableMouse(true)

    f.gph = UI.Text(f.row1, 16, C.gold, "num")
    f.gph:SetPoint("LEFT", f.sep1, "RIGHT", 7, 0)
    f.gph:SetJustifyH("LEFT")

    f.gphUnit = UI.Text(f.row1, 12, C.text3, "body")
    f.gphUnit:SetPoint("BOTTOMLEFT", f.gph, "BOTTOMRIGHT", 1, 1)
    f.gphUnit:SetText(L.GPH_UNIT_SHORT or "/h")

    f.dotSep = UI.Text(f.row1, 12, MICRO_DOT_COL, "body")
    f.dotSep:SetPoint("LEFT", f.gphUnit, "RIGHT", 5, 0)
    f.dotSep:SetText("·")

    f.total = UI.Text(f.row1, 12, C.text2, "num")
    f.total:SetPoint("LEFT", f.dotSep, "RIGHT", 5, 0)
    f.total:SetJustifyH("LEFT")
    f.total:SetWordWrap(false)

    view.navigate(f.gphHit, false, function() view.editGoal(f) end)

    -- 3 borderless ghost controls anchored cleanly to right edge
    f.closeBtn = UI.IconButton(f.row1, 20, "close", C.text3, C.emberRim, function()
        HUD.SetShown(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", f.row1, "RIGHT", -6, 0)
    wireTip(f.closeBtn, ns.TITLE, L.TIP_HIDE_HUD)

    f.winBtn = view.menuButton(f.row1, 20)
    f.winBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -2, 0)

    f.swapBtn = UI.IconButton(f.row1, 20, "expand", C.text2, C.white, function()
        HUD.SwapMode()
    end, true)
    f.swapBtn:SetPoint("RIGHT", f.winBtn, "LEFT", -2, 0)
    wireTip(f.swapBtn, L.MODE_COMPACT, L.TIP_SWAP_TO_MICRO)

    -- Row 2 (only shown in instances / with lockouts or low bags): Run Timer + Low Bags | Pips + x/5 + Reset
    f.row2 = CreateFrame("Frame", nil, f)
    f.row2:SetPoint("TOPLEFT", f.row1, "BOTTOMLEFT", 0, 0)
    f.row2:SetPoint("TOPRIGHT", f.row1, "BOTTOMRIGHT", 0, 0)
    f.row2:SetHeight(26)

    f.rowRule = f.row2:CreateTexture(nil, "ARTWORK")
    f.rowRule:SetPoint("TOPLEFT", f.row2, "TOPLEFT", 8, 0)
    f.rowRule:SetPoint("TOPRIGHT", f.row2, "TOPRIGHT", -8, 0)
    f.rowRule:SetHeight(1)
    UI.SetColor(f.rowRule, C.edge, 0.45)

    f.runHit = CreateFrame("Button", nil, f.row2)
    f.runHit:SetPoint("LEFT", f.row2, "LEFT", 6, 0)
    f.runHit:SetSize(74, 22)
    f.runHit:EnableMouse(true)
    view.navigate(f.runHit, true)

    f.runZoneIco = UI.Unsnap(f.row2:CreateTexture(nil, "ARTWORK"))
    f.runZoneIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.runZoneIco:SetPoint("LEFT", f.row2, "LEFT", 8, 0)
    f.runZoneIco:Hide()
    f.runIcoKey = f.row2:CreateTexture(nil, "BORDER")
    f.runIcoKey:SetPoint("TOPLEFT", f.runZoneIco, "TOPLEFT", -1, 1)
    f.runIcoKey:SetPoint("BOTTOMRIGHT", f.runZoneIco, "BOTTOMRIGHT", 1, -1)
    f.runIcoKey:SetColorTexture(0, 0, 0, 0.9)
    f.runIcoKey:Hide()

    f.runVecIco = UI.Unsnap(f.row2:CreateTexture(nil, "ARTWORK"))
    f.runVecIco:SetSize(12, 12)
    f.runVecIco:SetPoint("LEFT", f.row2, "LEFT", 8, 0)
    ns.Media.SetIcon(f.runVecIco, "dungeon")
    f.runVecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    f.runIco = f.runVecIco

    f.runFs = UI.Text(f.row2, 12, C.okText, "num")
    f.runFs:SetPoint("LEFT", f.runIco, "RIGHT", 5, 0)
    f.runFs:SetJustifyH("LEFT")
    f.runFs:SetWordWrap(false)

    f.runMeasure = UI.Text(f.row2, 12, C.text, "num")
    f.runMeasure:SetPoint("TOPLEFT", f.row2, "TOPLEFT", 0, 0)
    f.runMeasure:SetWordWrap(false)
    f.runMeasure:SetAlpha(0)
    f._runSlotCache = {}

    f.bagHit = CreateFrame("Frame", nil, f.row2)
    f.bagHit:SetHeight(22)
    f.bagHit:EnableMouse(true)
    f.bagHit:RegisterForDrag("LeftButton")
    f.bagHit:SetScript("OnDragStart", startRootDrag)
    f.bagHit:SetScript("OnDragStop", stopRootDrag)
    f.bagHit:SetScript("OnEnter", function(self)
        local free = ns.Tracker and ns.Tracker.GetFreeBagSlots and ns.Tracker.GetFreeBagSlots()
        if ns.PlainNum(free) then
            showTip(self, L.BAGS_LOW:format(free), L.JUNK_TIP_TITLE, free <= 2 and C.emberRim or C.amber)
        end
    end)
    f.bagHit:SetScript("OnLeave", hideTip)

    f.bagIco = UI.Unsnap(f.row2:CreateTexture(nil, "ARTWORK"))
    f.bagIco:SetSize(12, 12)
    ns.Media.SetIcon(f.bagIco, "bag")
    f.bagFs = UI.Text(f.row2, 12, C.amber, "strong")
    f.bagFs:SetPoint("LEFT", f.bagIco, "RIGHT", 4, 0)
    f.bagFs:SetJustifyH("LEFT")
    f.bagFs:SetWordWrap(false)

    f.resetBtn = UI.IconButton(f.row2, 20, "reset", C.emberRim, C.white, function()
        ns.Lockouts.TriggerReset(false)
    end, false)
    f.resetBtn:SetPoint("RIGHT", f.row2, "RIGHT", -6, 0)
    f.resetBtn:HookScript("OnEnter", resetTooltip)
    f.resetBtn:HookScript("OnLeave", hideTip)

    f.pipBox = CreateFrame("Frame", nil, f.row2)
    f.pipBox:SetSize(80, 20)
    f.pipBox:EnableMouse(true)
    f.pipBox:RegisterForDrag("LeftButton")
    f.pipBox:SetScript("OnDragStart", startRootDrag)
    f.pipBox:SetScript("OnDragStop", stopRootDrag)
    f.pipBox:SetScript("OnEnter", showLockoutTooltip)
    f.pipBox:SetScript("OnLeave", hideTip)
    f.pips = makePips(f.pipBox, true, "LEFT", 0, 0)
    f.lockTxt = UI.Text(f.pipBox, 12, C.text2, "num")
    f.lockTxt:SetPoint("RIGHT", 0, 0)

    -- Dedicated borderless 3px Gold Goal progress bar
    f.goalTrack = CreateFrame("Frame", nil, f)
    f.goalTrack:SetHeight(3)
    local gtBg = f.goalTrack:CreateTexture(nil, "BACKGROUND")
    gtBg:SetAllPoints(f.goalTrack)
    UI.SetColor(gtBg, C.stone2, 0.92)
    f.goalFill = f.goalTrack:CreateTexture(nil, "ARTWORK")
    f.goalFill:SetPoint("TOPLEFT", 0, 0)
    f.goalFill:SetPoint("BOTTOMLEFT", 0, 0)
    f.goalFill:SetWidth(1)
    UI.SetColor(f.goalFill, C.gold, 0.95)
    UI.ShowWhen(f.goalTrack, false)

    -- Shared 24px context bag-action slot (Drop Junk > Disenchant > Open Container)
    f.deSlot = CreateFrame("Frame", nil, f)
    f.deSlot:SetSize(MICRO_BASE_W - 12, 24)
    UI.ShowWhen(f.deSlot, false)

    f.junkBtn = UI.ActionButton(f.deSlot, MICRO_BASE_W - 12, 24, "clear", "", "stone", clickJunk)
    f.junkBtn:HookScript("OnHide", clearJunk)
    f.junkBtn:SetPoint("TOPLEFT", f.deSlot, "TOPLEFT", 0, 0)
    f.junkBtn:HookScript("OnEnter", function(self)
        if ns.BagActions and ns.BagActions.ShowJunkTooltip then
            ns.BagActions.ShowJunkTooltip(self)
        end
    end)
    f.junkBtn:HookScript("OnLeave", hideTip)
    f.junkBtn:Hide()

    return f
end

-- Spend spare space on the reference time. It must never grow the bar,
-- displace a bag warning or force an inline goal onto another row.
local function placeRecord(f, best, fl, left, room)
    local used = 0
    if best and room > 24 then
        if not f.runPb then
            f.runPb = UI.Text(f.row2, 12, C.text2, "num")
            f.runPb:SetJustifyH("LEFT")
            f.runPb:SetWordWrap(false)
            f.runPbIco = view.recordIcon(f.row2, f.runPb)
        end
        if f._recordFl ~= fl then
            f._recordFl = fl
            UI.SetFloatingLegibility(f.runPb, fl, 12, "num")
        end
        if f._recordTime ~= best then
            f._recordTime = best
            ns.Media.SetText(f.runPb, ns.FormatDuration(best))
        end
        local width = 24 + measureTextW(f.runPb, 40)
        if width <= room then
            used = width
            if f._recordStart ~= left then
                f._recordStart = left
                f.runPb:ClearAllPoints()
                f.runPb:SetPoint("LEFT", f.row2, "LEFT", left + 24, 0)
            end
        end
    end
    if f.runPb then
        UI.ShowWhen(f.runPb, used > 0)
        UI.ShowWhen(f.runPbIco, used > 0)
        UI.FloatingShade(f.row2, f.runPbIco, fl and used > 0)
    end
    return used
end

function view.layoutMicro(f, stats, run, lockCount, nextFreeIn, now, sameRun, sameCount)
    local cfg = ns.db.hud
    local L = ns.L
    local fl = cfg.frameless and true or false
    local alpha = fl and 0 or (cfg.bgAlpha or 0.90)
    local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
    local shownGph = useNet and stats.netGph or stats.gph
    local shownTotal = useNet and stats.net or stats.gross
    local isLiveOrData = stats.running or stats.hasData
    local metaCol = fl and FRAMELESS_META_COL or C.text3

    if f._cFl ~= fl or f._cAlpha ~= alpha then
        f._cFl, f._cAlpha = fl, alpha
        UI.SetColor(f.bg, C.void, alpha)
        f.sheen:SetShown(not fl and alpha >= 0.4)
        f.keyline:SetShown(not fl and alpha >= 0.25)
        f.border:SetShown(not fl)
        f.sep1:SetShown(not fl)
    end

    UI.StylePlayback(f.playBtn, stats.running, stats.hasData or stats.autoPauseReason, fl, true)

    local readyState = not isLiveOrData and not stats.autoPauseReason
    local gphKey = UI.GphDisplayKey(shownGph)
    local gphStr = readyState and L.READY
        or (stats.elapsed < 60 and UI.TickDuration(stats.elapsed, false) or UI.TickGPH(shownGph, gphKey))
    -- Seven figures would push the total out of the bar.
    local gphSize = (readyState and 14) or (#gphStr > 8 and 13 or 16)
    if f._gphSize ~= gphSize or f._gphFl ~= fl then
        f._gphSize, f._gphFl = gphSize, fl
        UI.SetFloatingLegibility(f.gph, fl, gphSize, readyState and "strong" or "num")
    end
    f.gph:SetText(gphStr)
    f.gphUnit:SetText((readyState or stats.elapsed < 60) and "" or L.GPH_UNIT_SHORT .. (stats.ahEstCopper > 0 and "*" or ""))
    local gphCol
    if isLiveOrData then
        gphCol = shownGph ~= 0 and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
        f.gph:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        f.gphUnit:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
    else
        gphCol = fl and C.text or (readyState and C.text2 or C.textDim)
        f.gph:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        f.gphUnit:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
    end
    hudCache.shownGph, hudCache.gphKey, hudCache.gphStr, hudCache.gphCol = shownGph, gphKey, gphStr, gphCol
    local unitW = measureTextW(f.gphUnit, 14)
    local gphW = measureTextW(f.gph, 24) + 1 + unitW

    local editingTotal = f.goalEdit and f.goalEdit:IsShown()
    local showTot = cfg.showSessionTotal and not editingTotal
    UI.ShowWhen(f.dotSep, showTot)
    local microDotCol = fl and C.text2 or MICRO_DOT_COL
    f.dotSep:SetTextColor(microDotCol[1], microDotCol[2], microDotCol[3], 1)
    UI.ShowWhen(f.total, showTot)
    local totW = 0
    local goalGold = tonumber(cfg.goldGoal) or 0
    if showTot then
        f.total:SetWidth(0)
        if goalGold > 0 then
            local reached = shownTotal >= goalGold * 10000
            f.total:SetText(("%s/%s"):format(totalText(shownTotal, stats, true), ns.FormatGoal(goalGold)))
            local tc = reached and C.okText or (shownTotal ~= 0 and UI.MoneyColorNum(shownTotal, false) or metaCol)
            f.total:SetTextColor(tc[1], tc[2], tc[3], 1)
        else
            f.total:SetText(totalText(shownTotal, stats))
            local tc = (isLiveOrData and shownTotal ~= 0) and UI.MoneyColorNum(shownTotal, false) or (fl and C.text2 or C.textDim)
            f.total:SetTextColor(tc[1], tc[2], tc[3], 1)
        end
        totW = 14 + measureTextW(f.total, 20)
    end
    local totalSlotW = math.max(totW, editingTotal and 74 or 0)
    f.gphHit:SetWidth(gphW + totalSlotW + 6)
    local row1MinW = 66 + gphW + totalSlotW + 10 + 76

    local last = (cfg.showRunTimer and ns.RunReview.Latest(now)) or nil
    local showRun = cfg.showRunTimer and (run.active or last ~= nil)
    local lowBags = type(stats.freeBagSlots) == "number" and stats.freeBagSlots <= ns.Tracker.BAG_WARNING
    local showInst = shouldShowInstances(lockCount, run)
    local showReset = showInst and cfg.showResetBtn
    local showRow2 = showRun or lowBags or showInst
    hudCache.showRun, hudCache.recap, hudCache.showInst, hudCache.canReset = showRun, last, showInst, nil
    if not sameRun then hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = nil, nil, nil end

    f.row1:SetHeight(showRow2 and 28 or 30)
    UI.ShowWhen(f.row2, showRow2)

    local row2MinW = 0
    local row2LeftW, runEnd = 0, 0
    if showRow2 then
        UI.ShowWhen(f.rowRule, not fl)

        if not showRun then
            f.runZoneIco:Hide()
            f.runVecIco:Hide()
            if f.bestLine then f.bestLine:Hide() end
            if f.runVecIco._farmShade then f.runVecIco._farmShade:Hide() end
            if f.runIcoKey then f.runIcoKey:Hide() end
        end
        UI.ShowWhen(f.runFs, showRun)
        UI.ShowWhen(f.runHit, showRun)
        local leftW = 8
        local runSlotW = 0
        if sameRun then
            runSlotW = hudCache.runTimeSlotW
            leftW = leftW + f.runIco:GetWidth() + 5 + runSlotW
            runEnd = leftW
        elseif showRun then
            local best = last and last.isNewPB and run.pbFlash
            local icoW = applyRunIcon(f, last or run, run.paused, 12, 16, best)
            f.runFs:ClearAllPoints()
            f.runFs:SetPoint("LEFT", f.runIco, "RIGHT", 5, 0)
            local recap = last and ns.RunReview.Amount(last)
            if last then
                local duration = ns.FormatDuration(last.duration)
                ns.Media.SetText(f.runFs, duration .. " · " .. recap)
                if measureTextW(f.runFs) > (lowBags and 98 or 144) then ns.Media.SetText(f.runFs, duration) end
            else
                f.runFs:SetText(UI.TickDuration(run.elapsed, false))
            end
            local rc = best and C.gold or (last and C.text or (run.paused and C.amber or C.text))
            f.runFs:SetTextColor(rc[1], rc[2], rc[3], 1)
            runSlotW = measureTextW(f.runFs, 40)
            if not last then
                runSlotW = runTimeSlotW(f, run.elapsed, runSlotW)
                hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = run.elapsed, runSlotW, runTimeClass(run.elapsed)
            end
            leftW = leftW + icoW + 5 + runSlotW
            runEnd = leftW
        end

        UI.ShowWhen(f.bagIco, lowBags)
        UI.FloatingShade(f.row2, f.bagIco, fl and lowBags)
        UI.ShowWhen(f.bagFs, lowBags)
        UI.ShowWhen(f.bagHit, lowBags)
        if lowBags then
            f.bagFs:SetWidth(0)
            local bc = stats.freeBagSlots <= 2 and C.emberRim or C.amber
            f.bagFs:SetText(L.BAGS_LOW:format(stats.freeBagSlots))
            f.bagFs:SetTextColor(bc[1], bc[2], bc[3], 1)
            f.bagIco:SetVertexColor(bc[1], bc[2], bc[3], 1)
            f.bagIco:ClearAllPoints()
            if showRun then
                f.bagIco:SetPoint("LEFT", f.runIco, "RIGHT", 5 + runSlotW + 8, 0)
                leftW = leftW + 8
            else
                f.bagIco:SetPoint("LEFT", f.row2, "LEFT", 8, 0)
            end
            local bagW = 12 + 4 + measureTextW(f.bagFs, 14)
            f.bagHit:ClearAllPoints()
            f.bagHit:SetPoint("LEFT", f.bagIco, "LEFT", -2, 0)
            f.bagHit:SetWidth(bagW + 4)
            leftW = leftW + bagW
        end
        row2LeftW = leftW

        UI.ShowWhen(f.resetBtn, showReset)
        if showReset then
            hudCache.canReset = styleResetButton(f.resetBtn, true, fl, lockCount, nextFreeIn)
        end

        UI.ShowWhen(f.pipBox, showInst)
        local rightW = 8
        local soloLock = showInst and not showRun and not lowBags
        if showInst and sameCount and f._resetShown == showReset and f._soloLock == soloLock
            and (lockCount < CAP or hudCache.lockNextSec == nextFreeIn) then
            rightW = f._lockWidth
        elseif showInst then
            updatePips(f.pips, lockCount, fl)
            local full = lockCount >= CAP
            local txt = ns.Lockouts.StartText(lockCount, nextFreeIn, true)
            if full and not nextFreeIn then
                txt = ("%d/%d · %s"):format(lockCount, CAP, txt)
            end
            f.lockTxt:SetText(txt)
            local lc = lockCount >= CAP and C.emberRim or (lockCount == CAP - 1 and C.amber or C.text2)
            f.lockTxt:SetTextColor(lc[1], lc[2], lc[3], 1)
            local pipW = math.max(80, (full and 0 or CAP * 11 + 4) + measureTextW(f.lockTxt, 22))
            f.pipBox:SetWidth(pipW)
            f.pipBox:ClearAllPoints()
            f.lockTxt:ClearAllPoints()
            if soloLock and full then
                f.lockTxt:SetPoint("LEFT", f.pipBox, "LEFT", 0, 0)
                f.pipBox:SetPoint("LEFT", f.row2, "LEFT", 8, 0)
                rightW = (showReset and 32 or 8) + pipW
            elseif showReset then
                f.lockTxt:SetPoint("RIGHT", f.pipBox, "RIGHT", 0, 0)
                f.pipBox:SetPoint("RIGHT", f.resetBtn, "LEFT", -6, 0)
                rightW = 6 + 20 + 6 + pipW
            else
                f.lockTxt:SetPoint("RIGHT", f.pipBox, "RIGHT", 0, 0)
                f.pipBox:SetPoint("RIGHT", f.row2, "RIGHT", -8, 0)
                rightW = 8 + pipW
            end
            f._lockWidth, f._resetShown, f._soloLock = rightW, showReset, soloLock
        end
        row2MinW = leftW + 12 + rightW
    end

    local hudAct = getHudAction(cfg)
    local showAction = (hudAct ~= nil)

    -- Steady base width (256px) capped at 312px; clamp overflow text cleanly against right dividers when capped
    local rawW = math.max(MICRO_BASE_W, row1MinW, row2MinW)
    local w = math.min(MICRO_MAX_W, math.ceil(rawW / 8) * 8)
    local totClamped = false
    if showTot then
        local availTotW = math.max(24, w - (66 + gphW + 14 + 10 + 76))
        if (totW - 14) > availTotW then
            totClamped = true
            -- A partial goal like "13,707g/2…" is misleading. Keep the amount
            -- and progress line here, with the full target in the tooltip.
            if goalGold > 0 then
                f.total:SetText(totalText(shownTotal, stats))
                if measureTextW(f.total, 20) > availTotW then
                    f.total:SetText(("%d%%"):format(UI.GoalPercent(shownTotal, goalGold * 10000)))
                end
            end
            f.total:SetWidth(availTotW)
            f.gphHit:SetWidth(math.max(40, w - 66 - 76 - 4))
        end
    end
    hudCache.microW, hudCache.microUnitW, hudCache.microGphW = w, unitW, gphW
    hudCache.microTotW, hudCache.microTotSlotW, hudCache.microRow2MinW = totW, totalSlotW, row2MinW
    hudCache.microShowTot, hudCache.microTotClamped = showTot, totClamped
    if showRow2 and lowBags and row2MinW > w then
        local curBagTxtW = measureTextW(f.bagFs, 14)
        local availBagW = math.max(20, curBagTxtW - (row2MinW - w))
        f.bagFs:SetWidth(availBagW)
        f.bagHit:SetWidth(12 + 4 + availBagW + 4)
    end
    local baseH = showRow2 and 58 or 34
    local showGoalBar = (goalGold > 0) and not fl
    local best = showRun and not last and not lowBags and run.pb
    local room = w - row2MinW
    if showGoalBar and not showInst then room = math.min(room, w - row2LeftW - 22 - 56) end
    local extra = placeRecord(f, best, fl, row2LeftW, room)
    row2LeftW = row2LeftW + extra
    if showRun and f._runWidth ~= runEnd + extra - 2 then
        f._runWidth = runEnd + extra - 2
        f.runHit:SetWidth(f._runWidth)
    end
    UI.ShowWhen(f.goalTrack, showGoalBar)
    if showGoalBar then
        local inlineGoal = showRow2 and not showInst and ((w - row2LeftW - 22) >= 56)
        local trackW, trackH
        f.goalTrack:ClearAllPoints()
        if inlineGoal then
            trackW = w - row2LeftW - 22
            trackH = 5
            f.goalTrack:SetPoint("RIGHT", f.row2, "RIGHT", -8, 0)
        else
            trackW = w - 14
            trackH = 3
            f.goalTrack:SetPoint("TOPLEFT", f, "TOPLEFT", 7, -(baseH - 1))
            baseH = baseH + 6
        end
        f.goalTrack:SetSize(trackW, trackH)
        UI.PaintGoal(f.goalFill, trackW, shownTotal, goalGold * 10000)
    end
    local h = baseH

    UI.ShowWhen(f.deSlot, showAction)
    if showAction then
        local slotW = w - 12
        if f._deW ~= slotW or f._deY ~= baseH then
            f._deW, f._deY = slotW, baseH
            f.deSlot:SetSize(slotW, 24)
            f.deSlot:ClearAllPoints()
            f.deSlot:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -(baseH + 2))
            f.junkBtn:SetSize(slotW, 24)
        end
        h = baseH + 31
    end

    view.finishLayout(f, w, h, hudAct, fl, showAction)
end
