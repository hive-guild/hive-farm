local _, ns = ...
local HUD, UI, C = ns.HUD, ns.UI, ns.UI.COLOR
local view = HUD.View
local FRAMELESS_META_COL = view.FRAMELESS_META_COL
local MICRO_BASE_W = view.MICRO_BASE_W
local MICRO_MAX_W = view.MICRO_MAX_W
local applyRunIcon = view.applyRunIcon
local clearJunk = view.clearJunk
local clickJunk = view.clickJunk
local getHudAction = view.getHudAction
local hideTip = view.hideTip
local hudCache = view.hudCache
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

    -- Row 2: Run timer and low bags | marks, count and Reset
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
        if f._recordTime ~= best or not f._recordW then
            f._recordTime = best
            ns.Media.SetText(f.runPb, ns.FormatDuration(best))
            f._recordW = 24 + measureTextW(f.runPb, 40)
        end
        local width = f._recordW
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

function view.layoutMicro(f, stats, run, lockCount, nextFreeIn, now, sameRun)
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
    local unitStr = (readyState or stats.elapsed < 60) and "" or L.GPH_UNIT_SHORT .. (stats.ahEstCopper > 0 and "*" or "")
    -- Seven figures would push the total out of the bar.
    local gphSize = (readyState and 14) or (#gphStr > 8 and 13 or 16)
    local fontChanged = f._gphSize ~= gphSize or f._gphFl ~= fl
    if fontChanged then
        f._gphSize, f._gphFl = gphSize, fl
        UI.SetFloatingLegibility(f.gph, fl, gphSize, readyState and "strong" or "num")
    end
    if f._gphStr ~= gphStr or fontChanged then
        f._gphStr = gphStr
        f.gph:SetText(gphStr)
        f._gphTxtW = measureTextW(f.gph, 24)
    elseif not f._gphTxtW then
        f._gphTxtW = measureTextW(f.gph, 24)
    end
    if f._unitStr ~= unitStr or fontChanged then
        f._unitStr = unitStr
        f.gphUnit:SetText(unitStr)
        f._unitW = measureTextW(f.gphUnit, 14)
    elseif not f._unitW then
        f._unitW = measureTextW(f.gphUnit, 14)
    end
    local gphCol, unitCol
    if isLiveOrData then
        gphCol = shownGph ~= 0 and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
        unitCol = metaCol
    else
        gphCol = fl and C.text or (readyState and C.text2 or C.textDim)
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
    local unitW = f._unitW
    local gphW = f._gphTxtW + 1 + unitW

    local editingTotal = f.goalEdit and f.goalEdit:IsShown()
    local showTot = cfg.showSessionTotal and not editingTotal
    UI.ShowWhen(f.dotSep, showTot)
    local microDotCol = fl and C.text2 or MICRO_DOT_COL
    if f._dotCol ~= microDotCol then
        f._dotCol = microDotCol
        f.dotSep:SetTextColor(microDotCol[1], microDotCol[2], microDotCol[3], 1)
    end
    UI.ShowWhen(f.total, showTot)
    local totW = 0
    local goalGold = tonumber(cfg.goldGoal) or 0
    local rawTotStr
    if showTot then
        local tc
        if goalGold > 0 then
            local reached = shownTotal >= goalGold * 10000
            rawTotStr = ("%s/%s"):format(totalText(shownTotal, stats, true), ns.FormatGoal(goalGold))
            tc = reached and C.okText or (shownTotal ~= 0 and UI.MoneyColorNum(shownTotal, false) or metaCol)
        else
            rawTotStr = totalText(shownTotal, stats)
            tc = (isLiveOrData and shownTotal ~= 0) and UI.MoneyColorNum(shownTotal, false) or (fl and C.text2 or C.textDim)
        end
        if f._totCol ~= tc then
            f._totCol = tc
            f.total:SetTextColor(tc[1], tc[2], tc[3], 1)
        end
        if f._totStr ~= rawTotStr or not f._totTxtW then
            f._totStr = rawTotStr
            if f._totWidth ~= 0 then
                f._totWidth = 0
                f.total:SetWidth(0)
            end
            f._totDisp = rawTotStr
            f.total:SetText(rawTotStr)
            f._totTxtW = measureTextW(f.total, 20)
        end
        totW = 14 + f._totTxtW
    end
    local totalSlotW = math.max(totW, editingTotal and 74 or 0)
    local row1MinW = 66 + gphW + totalSlotW + 10 + 76

    local last = (cfg.showRunTimer and ns.RunReview.Latest(now)) or nil
    local showRun = cfg.showRunTimer and (run.active or last ~= nil)
    local lowBags = type(stats.freeBagSlots) == "number" and stats.freeBagSlots <= ns.Tracker.BAG_WARNING
    local showInst = shouldShowInstances(lockCount, run)
    local showReset = showInst and cfg.showResetBtn
    local showRow2 = showRun or lowBags or showInst
    hudCache.showRun, hudCache.recap, hudCache.showInst, hudCache.canReset = showRun, last, showInst, nil
    if not sameRun then hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = nil, nil, nil end

    local row1H = showRow2 and 28 or 30
    if f._row1H ~= row1H then
        f._row1H = row1H
        f.row1:SetHeight(row1H)
    end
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
            local bagSlots = stats.freeBagSlots
            if f._bagSlots ~= bagSlots or not f._bagTxtW then
                f._bagSlots = bagSlots
                if f._bagFsW ~= 0 then
                    f._bagFsW = 0
                    f.bagFs:SetWidth(0)
                end
                local bc = bagSlots <= 2 and C.emberRim or C.amber
                f.bagFs:SetText(L.BAGS_LOW:format(bagSlots))
                f.bagFs:SetTextColor(bc[1], bc[2], bc[3], 1)
                f.bagIco:SetVertexColor(bc[1], bc[2], bc[3], 1)
                f._bagTxtW = measureTextW(f.bagFs, 14)
            end
            local bagAnchorX = showRun and (5 + runSlotW + 8) or -1
            local bagRunIco = showRun and f.runIco or nil
            if f._bagAnchorX ~= bagAnchorX or f._bagRunIco ~= bagRunIco then
                f._bagAnchorX, f._bagRunIco = bagAnchorX, bagRunIco
                f.bagIco:ClearAllPoints()
                if showRun then
                    f.bagIco:SetPoint("LEFT", f.runIco, "RIGHT", bagAnchorX, 0)
                else
                    f.bagIco:SetPoint("LEFT", f.row2, "LEFT", 8, 0)
                end
                f.bagHit:ClearAllPoints()
                f.bagHit:SetPoint("LEFT", f.bagIco, "LEFT", -2, 0)
            end
            if showRun then leftW = leftW + 8 end
            local bagW = 12 + 4 + f._bagTxtW
            if f._bagHitW ~= bagW + 4 then
                f._bagHitW = bagW + 4
                f.bagHit:SetWidth(bagW + 4)
            end
            leftW = leftW + bagW
        end
        row2LeftW = leftW

        UI.ShowWhen(f.resetBtn, showReset)
        if showReset then
            hudCache.canReset = styleResetButton(f.resetBtn, true, fl, lockCount, nextFreeIn)
        end

        UI.ShowWhen(f.pipBox, showInst)
        local rightW = 8
        if showInst then
            if not f.lockMeta then view.buildLockStatus(f, f.pipBox, true) end
            view.updateLockStatus(f, lockCount, nextFreeIn, fl)
            rightW = (showReset and 32 or 8) + f._lockWidth
            local solo = lockCount >= view.CAP and not showRun and not lowBags
            if f._resetShown ~= showReset or f._soloLock ~= solo then
                f._resetShown, f._soloLock = showReset, solo
                f.pipBox:ClearAllPoints()
                if solo then
                    f.pipBox:SetPoint("LEFT", f.row2, "LEFT", 8, 0)
                elseif showReset then
                    f.pipBox:SetPoint("RIGHT", f.resetBtn, "LEFT", -6, 0)
                else
                    f.pipBox:SetPoint("RIGHT", f.row2, "RIGHT", -8, 0)
                end
            end
        end
        row2MinW = leftW + 12 + rightW
    end

    local hudAct = getHudAction(cfg)
    local showAction = (hudAct ~= nil)

    -- Steady base width (256px) capped at 312px; clamp overflow text cleanly against right dividers when capped
    local rawW = math.max(MICRO_BASE_W, row1MinW, row2MinW)
    local w = math.min(MICRO_MAX_W, math.ceil(rawW / 8) * 8)
    local totClamped = false
    local gphHitW = gphW + totalSlotW + 6
    if showTot then
        local availTotW = math.max(24, w - (66 + gphW + 14 + 10 + 76))
        if (totW - 14) > availTotW then
            totClamped = true
            local disp = rawTotStr
            -- A partial goal like "13,707g/2…" is misleading. Keep the amount
            -- and progress line here, with the full target in the tooltip.
            if goalGold > 0 then
                disp = totalText(shownTotal, stats)
                if f._totDisp ~= disp then
                    f._totDisp = disp
                    f.total:SetText(disp)
                end
                if measureTextW(f.total, 20) > availTotW then
                    disp = ("%d%%"):format(UI.GoalPercent(shownTotal, goalGold * 10000))
                end
            end
            if f._totDisp ~= disp then
                f._totDisp = disp
                f.total:SetText(disp)
            end
            if f._totWidth ~= availTotW then
                f._totWidth = availTotW
                f.total:SetWidth(availTotW)
            end
            gphHitW = math.max(40, w - 66 - 76 - 4)
        else
            if f._totDisp ~= rawTotStr then
                f._totDisp = rawTotStr
                f.total:SetText(rawTotStr)
            end
            if f._totWidth ~= 0 then
                f._totWidth = 0
                f.total:SetWidth(0)
            end
        end
    end
    if f._gphHitW ~= gphHitW then
        f._gphHitW = gphHitW
        f.gphHit:SetWidth(gphHitW)
    end
    hudCache.microW, hudCache.microUnitW, hudCache.microGphW = w, unitW, gphW
    hudCache.microTotW, hudCache.microTotSlotW, hudCache.microRow2MinW = totW, totalSlotW, row2MinW
    hudCache.microShowTot, hudCache.microTotClamped = showTot, totClamped
    if showRow2 and lowBags then
        if row2MinW > w then
            local availBagW = math.max(20, (f._bagTxtW or 14) - (row2MinW - w))
            if f._bagFsW ~= availBagW then
                f._bagFsW = availBagW
                f.bagFs:SetWidth(availBagW)
            end
            local hitW = 12 + 4 + availBagW + 4
            if f._bagHitW ~= hitW then
                f._bagHitW = hitW
                f.bagHit:SetWidth(hitW)
            end
        elseif f._bagFsW ~= 0 then
            f._bagFsW = 0
            f.bagFs:SetWidth(0)
        end
    end
    local baseH = showRow2 and 58 or 34
    local showGoalBar = (goalGold > 0) and not fl
    local best = showRun and not last and not lowBags and run.pb
    local room = w - row2MinW
    if showGoalBar and not showInst then room = math.min(room, w - row2LeftW - 22 - 56) end
    local extra = placeRecord(f, best, fl, row2LeftW, room)
    if showInst then
        -- Only spend spare room on the icon. Keep the timer and the record
        -- visible at the same bar width even during a low-bag warning.
        local icon = f._lockIconWidth ~= nil and f._lockIconWidth <= f._lockWidth + room - extra
        local width = icon and math.max(f._lockWidth, f._lockIconWidth) or f._lockWidth
        if f._pipWidth ~= width then
            f._pipWidth = width
            f.pipBox:SetWidth(width)
        end
        UI.ShowWhen(f.lockGlyph, icon)
        UI.FloatingShade(f.pipBox, f.lockGlyph, fl and icon)
    end
    row2LeftW = row2LeftW + extra
    if showRun and f._runWidth ~= runEnd + extra - 2 then
        f._runWidth = runEnd + extra - 2
        f.runHit:SetWidth(f._runWidth)
    end
    UI.ShowWhen(f.goalTrack, showGoalBar)
    if showGoalBar then
        local inlineGoal = showRow2 and not showInst and ((w - row2LeftW - 22) >= 56)
        local trackW, trackH, trackY
        if inlineGoal then
            trackW = w - row2LeftW - 22
            trackH = 5
            trackY = 0
        else
            trackW = w - 14
            trackH = 3
            trackY = -(baseH - 1)
            baseH = baseH + 6
        end
        if f._goalTrackInline ~= inlineGoal or f._goalTrackW ~= trackW
            or f._goalTrackH ~= trackH or f._goalTrackY ~= trackY then
            f._goalTrackInline, f._goalTrackW, f._goalTrackH, f._goalTrackY = inlineGoal, trackW, trackH, trackY
            f.goalTrack:ClearAllPoints()
            if inlineGoal then
                f.goalTrack:SetPoint("RIGHT", f.row2, "RIGHT", -8, 0)
            else
                f.goalTrack:SetPoint("TOPLEFT", f, "TOPLEFT", 7, trackY)
            end
            f.goalTrack:SetSize(trackW, trackH)
        end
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
