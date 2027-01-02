-- HUD.lua: shared HUD state, clock, interaction, and positioning of the secure action overlay.
local _, ns = ...

local HUD = {}
ns.HUD = HUD

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5
local TILE_W = 286

local root, compactBox, microBox, deBtn
local view = {}
HUD.View = view
local built = false
local confirmSession
view.confirmResetUntil = 0
local lastEffScale = nil
local FRAMELESS_META_COL = { 0.82, 0.86, 0.92 }
local statsBuf, runBuf = {}, {}
local hudCache = {}
local hudQueued, hudDirty, hudLootOnly = false, false, true

local TILE_MARKS = { anchor = "TOPLEFT", x = 32, y = -18, step = 24, gap = 3, height = 6 }
local MICRO_MARKS = { anchor = "LEFT", x = 0, y = 0, step = 11, gap = 2, height = 4 }
local TILE_CLOCK_MARKS = { anchor = "TOPLEFT", x = 112, y = -26, step = 11, gap = 3, height = 4, center = true }
local MICRO_CLOCK_MARKS = { anchor = "RIGHT", x = -23, y = -7, step = 5, gap = 2, height = 4, center = true }

-- Whole pixels at any scale. Otherwise marks in one row differ by a pixel in width and gap.
function view.fitPips(marks)
    local unit = UI.Pixel(marks.owner)
    local function whole(v) return math.max(1, math.floor(v / unit + 0.5)) * unit end
    local layout = marks.layout
    local step, gap = whole(layout.step), whole(layout.gap)
    local height = 2 * whole(layout.height / 2)
    local x = layout.x
    if layout.center then
        local shift = ((layout.step - step) * CAP - layout.gap + gap) / 2
        x = x + math.floor(shift / unit + 0.5) * unit
    end
    for i, mark in ipairs(marks) do
        mark:SetSize(step - gap, height)
        mark:ClearAllPoints()
        mark:SetPoint("LEFT", marks.owner, layout.anchor, x + (i - 1) * step, layout.y)
        mark.edge:ClearAllPoints()
        mark.edge:SetPoint("TOPLEFT", mark, "TOPLEFT", -unit, unit)
        mark.edge:SetPoint("BOTTOMRIGHT", mark, "BOTTOMRIGHT", unit, -unit)
    end
end

local function makePips(parent, micro, anchor, x, y)
    local row = micro and MICRO_MARKS or TILE_MARKS
    if anchor then -- The tour places its own sample strip.
        row = { anchor = anchor, x = x, y = y, step = 11, gap = micro and 2 or 3, height = 4, center = true }
    end
    local marks = { owner = parent, row = row, layout = row, clock = micro and MICRO_CLOCK_MARKS or TILE_CLOCK_MARKS }
    for i = 1, CAP do
        -- Plain rectangles with an even height sit on whole pixels. A slanted
        -- texture this small only ever shows half-covered edges.
        local mark = parent:CreateTexture(nil, "ARTWORK")
        local edge = parent:CreateTexture(nil, "BORDER")
        edge:SetColorTexture(0, 0, 0, 0.88)
        edge:Hide()
        mark.edge = edge
        marks[i] = mark
    end
    view.fitPips(marks)
    return marks
end

local function showTip(owner, title, body, titleCol)
    local tip = _G.GameTooltip
    if not tip or not owner then return end
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    if title then
        local tc = titleCol or C.gold
        tip:AddLine(title, tc[1], tc[2], tc[3])
    end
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

local function showLockoutTooltip(owner)
    if ns.Lockouts and ns.Lockouts.ShowLockoutTooltip then
        ns.Lockouts.ShowLockoutTooltip(owner)
    end
end

local function showNewSessionTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    if not tip or not owner or not L then return end
    local confirming = ns.Now() < view.confirmResetUntil
    local st = ns.Tracker and ns.Tracker.GetStats and ns.Tracker.GetStats() or {}
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.BTN_NEW_SESSION, confirming and C.emberRim or C.gold)
    tip:AddLine(confirming and L.TIP_NEW_CONFIRM or L.TIP_NEW_SESSION, C.text2[1], C.text2[2], C.text2[3], true)
    if st.hasData then
        local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
        local tot = useNet and st.net or st.gross
        local star = (st.ahEstCopper or 0) > 0 and "*" or ""
        UI.TipSpacer(tip)
        UI.TipRow(
            tip,
            L.TIP_NEW_CURRENT or "Current",
            ("%s%s (%s)"):format(ns.FormatGold(tot or 0, true), star, ns.FormatDuration(st.elapsed or 0, true)),
            C.text2,
            C.text
        )
    end
    tip:Show()
end

local function startRootDrag()
    if not root or (ns.db and ns.db.hud.locked) then return end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
    if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
    root:StartMoving()
end

local function isTopAnchor(pt, relPt)
    return (pt == "TOPLEFT" and relPt == "TOPLEFT")
        or (pt == "TOPRIGHT" and relPt == "TOPRIGHT")
end

local function normalizeRootAnchor(save, fallbackSave)
    if not root or not UIParent then return false end
    local left = root.GetLeft and root:GetLeft()
    local right = root.GetRight and root:GetRight()
    local top = root.GetTop and root:GetTop()
    local pw = UIParent.GetWidth and UIParent:GetWidth()
    local ph = UIParent.GetHeight and UIParent:GetHeight()
    if not (ns.PlainNum(left) and ns.PlainNum(right) and ns.PlainNum(top)
        and right > left and ns.PlainNum(pw) and pw > 0 and ns.PlainNum(ph) and ph > 0) then
        if save and fallbackSave and ns.db then
            local pt, _, relPt, x, y = root:GetPoint(1)
            ns.db.hud.point, ns.db.hud.relPoint = pt, relPt
            ns.db.hud.x, ns.db.hud.y = math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5)
        end
        return false
    end
    local rEff = root.GetEffectiveScale and root:GetEffectiveScale()
    local pEff = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    local s = (ns.PlainNum(rEff) and ns.PlainNum(pEff) and pEff > 0) and (rEff / pEff)
        or (root.GetScale and root:GetScale()) or 1
    if not ns.PlainNum(s) or s <= 0 then s = 1 end

    local pLeft = (UIParent.GetLeft and UIParent:GetLeft()) or 0
    local pRight = (UIParent.GetRight and UIParent:GetRight()) or (pLeft + pw)
    local pTop = (UIParent.GetTop and UIParent:GetTop()) or ph
    if not ns.PlainNum(pLeft) then pLeft = 0 end
    if not ns.PlainNum(pRight) or pRight <= pLeft then pRight = pLeft + pw end
    if not ns.PlainNum(pTop) or pTop <= 0 then pTop = ph end

    local cxParent = ((left + right) * 0.5) * s
    local pt = (cxParent >= (pLeft + pRight) * 0.5) and "TOPRIGHT" or "TOPLEFT"
    local x = math.floor(((pt == "TOPRIGHT") and (right - (pRight / s)) or (left - (pLeft / s))) + 0.5)
    local y = math.floor((top - (pTop / s)) + 0.5)

    root:ClearAllPoints()
    root:SetPoint(pt, UIParent, pt, x, y)
    if save and ns.db then
        ns.db.hud.point, ns.db.hud.relPoint = pt, pt
        ns.db.hud.x, ns.db.hud.y = x, y
    end
    return true
end

local function stopRootDrag()
    if not root then return end
    root:StopMovingOrSizing()
    if ns.db then
        normalizeRootAnchor(true, true)
        HUD.Refresh()
    end
end

-- The gear keeps its familiar toggle. Its secondary click always leads
-- to HUD settings, even when a different tab is already open.
function view.menuButton(parent, size)
    local b = UI.IconButton(parent, size, "gear", C.text2, C.white, function(_, button)
        hideTip()
        if button == "RightButton" then ns.Window.Show("hud") else ns.Window.Toggle() end
    end, true)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:HookScript("OnEnter", function(self)
        local tip, L = _G.GameTooltip, ns.L
        if not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, ns.TITLE, C.gold)
        UI.TipHint(tip, L.TIP_KEY_LCLICK, L.TIP_OPEN_WINDOW)
        UI.TipHint(tip, L.TIP_KEY_RCLICK, L.NAV_HUD)
        tip:Show()
    end)
    b:HookScript("OnLeave", hideTip)
    return b
end

-- Give the two navigation targets a highlight only while they accept clicks.
-- Keep it off transparent HUDs, where the game supplies the background.
local function showTarget(button)
    local cfg = ns.db.hud
    if not view.lastMousePass and not cfg.frameless and (cfg.bgAlpha or 0.9) >= 0.4 then
        view.lit = button
        if not button.light then
            button.light = button:CreateTexture(nil, "BACKGROUND")
            button.light:SetAllPoints(button)
            UI.SetColor(button.light, C.white, 0.07)
        end
        button.light:Show()
    end
    button.tip(button)
end

local function clearTarget(button)
    if view.lit == button then view.lit = nil end
    if button.light then button.light:Hide() end
end

local function leaveTarget(button)
    clearTarget(button)
    hideTip()
end

-- A drag should never open a page on release, even with a locked HUD.
function view.navigate(button, routes, editGoal)
    button.tip = routes and view.showRunTooltip or view.showGphTooltip
    button:SetScript("OnEnter", showTarget)
    button:SetScript("OnLeave", leaveTarget)
    button:SetScript("OnHide", function(self)
        clearTarget(self)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then hideTip() end
    end)
    if editGoal then button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    else button:RegisterForClicks("LeftButtonUp") end
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnMouseDown", function(self) self.dragged = nil end)
    button:SetScript("OnDragStart", function(self)
        self.dragged = true
        startRootDrag()
    end)
    button:SetScript("OnDragStop", stopRootDrag)
    button:SetScript("OnClick", function(self, key)
        if self.dragged or view.lastMousePass then return end
        hideTip()
        if editGoal and key ~= "RightButton" then
            if not UI.inCombat then editGoal() end
        elseif routes then
            local run = ns.RunReview.Latest() or ns.db.run
            if run then ns.Window.ShowRoutes(run) end
        else
            ns.Window.Show("session")
        end
    end)
end

local function showRunTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    if not tip or not owner or not L then return end
    local run = ns.Tracker.GetRunState()
    local last = ns.RunReview.Latest()
    if last then
        local _, count, _, cooldown = ns.Lockouts.GetSlots()
        tip:SetOwner(owner, UI.TipAnchor(owner))
        tip:ClearLines()
        local icon = ns.Media.ZoneIcon(last.name, last.key)
        UI.TipHeader(tip, last.name or L.RUN_LAST, C.gold, ns.FormatDuration(last.duration), C.text, icon, icon ~= nil)
        ns.RunReview.AddValue(tip, last)
        ns.RunReview.AddTypical(tip, last.key)
        if last.isNewPB and last.delta and last.delta < 0 then
            UI.TipRow(tip, L.NEW_PB, ns.FormatDelta(last.delta), C.gold, C.okText)
        elseif last.pb then
            UI.TipRow(tip, L.PB_LABEL, ns.FormatDuration(last.pb), C.text2, C.text)
        end
        ns.Routes.AddStatus(tip, last)
        if count > 0 then
            UI.TipRow(tip, L.LOCKOUTS_LABEL, ns.Lockouts.CountText(count, cooldown), C.text2, count >= CAP and C.amber or C.text)
        end
        if not view.lastMousePass then UI.TipHint(tip, L.TIP_KEY_LCLICK, L.ROUTE_COMPARE) end
        tip:Show()
        return
    end
    if not run or not run.active then return end
    local _, lockCount = ns.Lockouts.GetSlots()
    local ztex = ns.Media.ZoneIcon(run.name, run.key)
    local rightTag = run.paused and L.PAUSED or (run.delta and ns.FormatDelta(run.delta) or ns.FormatDuration(run.elapsed))
    local rightCol = run.paused and C.amber or (run.pb and (run.pace == "ahead" and C.okText or C.amber) or C.text2)

    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, run.name or L.RUN_LABEL, C.gold, rightTag, rightCol, ztex, ztex ~= nil)
    UI.TipRow(tip, L.RUN_LABEL, ns.FormatDuration(run.elapsed), C.text2, run.paused and C.amber or C.text)
    if run.pb then
        local pbRight = ns.FormatDuration(run.pb)
        if run.delta then
            pbRight = pbRight .. " (" .. ns.FormatDelta(run.delta) .. ")"
        end
        UI.TipRow(tip, L.PB_LABEL, pbRight, C.text2, C.text)
        if run.avg and (run.count or 0) > 0 then
            UI.TipRow(tip, L.TIP_RUN_AVG:format(run.count), ns.FormatDuration(run.avg), C.text2, C.text2)
        end
    else
        tip:AddLine(L.TIP_RUN_FIRST, C.text3[1], C.text3[2], C.text3[3])
    end

    local killed, bosses = ns.Routes.Progress(ns.db.run)
    if bosses or killed > 0 then
        UI.TipRow(tip, L.RUN_BOSSES, bosses and L.RUN_BOSSES_FMT:format(killed, bosses) or killed, C.text2, C.text)
    end

    if not run.paused and ns.Tracker.GetSessionDotState() == "ready" then
        tip:AddLine(L.HUD_RUN_READY_HINT, C.amber[1], C.amber[2], C.amber[3], true)
    else
        ns.RunReview.AddValue(tip, run)
    end
    ns.RunReview.AddTypical(tip, run.key)
    if lockCount >= 3 and run.elapsed < 720 then
        UI.TipSpacer(tip)
        UI.TipRow(tip, L.TIP_PACING_HEAD, L.TIP_PACING_UNDER:format(ns.FormatDuration(720 - run.elapsed)), C.amber, C.amber)
    end
    if not view.lastMousePass then UI.TipHint(tip, L.TIP_KEY_LCLICK, L.ROUTE_COMPARE) end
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

    local stateTag, stateCol
    if stats.running then
        stateTag = ns.FormatDuration(stats.elapsed, true)
        stateCol = C.okText
    elseif stats.hasData or stats.autoPauseReason then
        stateTag = UI.PauseLabel(stats.autoPauseReason)
        stateCol = C.amber
    else
        stateTag = L.READY
        stateCol = C.text3
    end

    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.SESSION_LABEL, C.gold, stateTag, stateCol)
    local star = stats.ahEstCopper > 0 and "*" or ""
    if stats.elapsed >= 60 then
        UI.TipRow(tip, L.KPI_GPH, ns.FormatGPH(shownGph) .. L.GPH_SUFFIX .. star, C.text2, UI.MoneyColor(shownGph, true))
    end
    UI.TipSpacer(tip)
    UI.AddReceipts(tip, stats)
    UI.AddBreakdown(tip, stats)
    if stats.ahEstCopper > 0 then
        tip:AddLine(L.STATS_FOOTNOTE, C.text3[1], C.text3[2], C.text3[3], true)
    end
    if stats.pendingCount > 0 then
        UI.TipRow(tip, L.PRICE_PENDING, tostring(stats.pendingCount), C.text2, C.amber)
    end

    local goalGold = tonumber(cfg.goldGoal) or 0
    if goalGold > 0 then
        local goalCopper = goalGold * 10000
        local pct = UI.GoalPercent(shownTotal, goalCopper)
        UI.TipSpacer(tip)
        UI.TipRow(
            tip,
            ("%s (%d%%)"):format(L.GOLD_GOAL_LABEL, pct),
            ("%s%s / %s"):format(ns.FormatGold(shownTotal, true), star, ns.FormatGoal(goalGold)),
            C.text2,
            shownTotal >= goalCopper and C.okText or UI.MoneyColor(shownTotal, true)
        )
        if shownTotal >= goalCopper then
            tip:AddLine(L.TIP_GOAL_DONE, C.okText[1], C.okText[2], C.okText[3])
        elseif shownGph > 0 then
            local rem = goalCopper - shownTotal
            local etaSec = math.ceil(rem * 3600 / shownGph)
            UI.TipRow(tip, L.TIP_GOAL_REMAINING, "~" .. ns.FormatDuration(etaSec, etaSec >= 3600), C.text2, C.text2)
        elseif stats.elapsed < 60 then
            tip:AddLine(L.TIP_GOAL_ETA_WAIT, C.text3[1], C.text3[2], C.text3[3])
        end
    end
    if not UI.inCombat and microBox and owner == microBox.gphHit then
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK, goalGold > 0 and L.TIP_GOAL_CLICK or L.TIP_GOAL_SET)
    end
    if not view.lastMousePass then
        if compactBox and owner == compactBox.gphBlock then UI.TipHint(tip, L.TIP_KEY_LCLICK, L.NAV_SESSION) end
        if microBox and owner == microBox.gphHit then UI.TipHint(tip, L.TIP_KEY_RCLICK, L.NAV_SESSION) end
    end
    tip:Show()
end

local function showGoalTooltip(owner)
    local tip, L = _G.GameTooltip, ns.L
    if not tip or not owner or not L or not ns.db then return end
    local goalGold = tonumber(ns.db.hud.goldGoal) or 0
    if goalGold <= 0 then return end
    local stats, pcfg = ns.Tracker.GetStats(), ns.db.prices
    local useNet = pcfg.deductRepairs or pcfg.deductConsumables
    local shownTotal = useNet and stats.net or stats.gross
    local shownGph = useNet and stats.netGph or stats.gph
    local goalCopper = goalGold * 10000
    local pct = UI.GoalPercent(shownTotal, goalCopper)
    local star = stats.ahEstCopper > 0 and "*" or ""
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, ("%s (%d%%)"):format(L.GOLD_GOAL_LABEL, pct), C.gold,
        ("%s%s / %s"):format(ns.FormatGold(shownTotal, true), star, ns.FormatGoal(goalGold)),
        shownTotal >= goalCopper and C.okText or UI.MoneyColor(shownTotal, true))
    if shownTotal >= goalCopper then
        tip:AddLine(L.TIP_GOAL_DONE, C.okText[1], C.okText[2], C.okText[3])
    elseif shownGph > 0 then
        local etaSec = math.ceil((goalCopper - shownTotal) * 3600 / shownGph)
        UI.TipRow(tip, L.TIP_GOAL_REMAINING, "~" .. ns.FormatDuration(etaSec, etaSec >= 3600), C.text2, C.text2)
    elseif stats.elapsed < 60 then
        tip:AddLine(L.TIP_GOAL_ETA_WAIT, C.text3[1], C.text3[2], C.text3[3])
    end
    if not UI.inCombat then
        UI.TipHint(tip, L.TIP_KEY_LCLICK, L.TIP_GOAL_CLICK)
    end
    tip:Show()
end

local function setEditing(f, active)
    if f.goalRow then
        f.goalTxt:SetShown(not active)
        f.goalTargetFs:SetShown(not active)
        f.goalPct:SetShown(not active)
    else
        local show = not active and ns.db.hud.showSessionTotal
        UI.ShowWhen(f.dotSep, show)
        UI.ShowWhen(f.total, show)
    end
end

local function closeGoalEditor(f)
    local eb = f and f.goalEdit
    if not eb or not eb:IsShown() then return end
    eb._initialGoal = nil
    eb:Hide()
    eb:ClearFocus()
    setEditing(f, false)
end

local function createGoalEditBox(f)
    local compact = f.goalRow ~= nil
    local parent, hit = f.goalRow or f.row1, f.goalRow or f.gphHit
    local eb = UI.GoalEditBox(parent)
    eb._opener = hit
    eb:SetSize(compact and 86 or 66, compact and 17 or 18)
    eb:SetPoint("LEFT", f.goalIco or f.gphUnit, "RIGHT", compact and 4 or 6, 0)
    eb:SetFrameLevel(hit:GetFrameLevel() + 5)
    if eb.SetTextInsets then eb:SetTextInsets(4, 14, 0, 0) end
    ns.Media.SetFont(eb, 12, "num")
    eb:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    eb:SetJustifyH("RIGHT")
    local bg = eb:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(eb)
    UI.SetColor(bg, C.void, 0.98)
    UI.Border(eb, C.gold, 0.95)
    local unit = UI.Text(eb, 12, C.text3, "num")
    unit:SetPoint("RIGHT", eb, "RIGHT", -4, 0)
    unit:SetText("g")
    eb:Hide()

    eb:HookScript("OnEditFocusLost", function()
        if not eb:IsShown() then return end
        closeGoalEditor(f)
        if not compact then HUD.Refresh() end
    end)
    return eb
end

function view.editGoal(f)
    if UI.InputLocked() or not ns.db then return end
    if f.goalEdit and f.goalEdit._dismissing then return end
    if not f.goalEdit then f.goalEdit = createGoalEditBox(f) end
    local eb, cur = f.goalEdit, ns.db.hud.goldGoal or 0
    eb:SetText(cur > 0 and tostring(cur) or "")
    setEditing(f, true)
    eb:Show()
    eb:SetFocus()
    eb:HighlightText()
    if not f.goalRow then HUD.Refresh() end
end

local function handleNewSessionClick(btn)
    local now = ns.Now()
    local st = ns.Tracker.GetStats(now)
    if not st.hasData and now >= view.confirmResetUntil then return end
    if st.hasData and now >= view.confirmResetUntil then
        view.confirmResetUntil, confirmSession = now + 4, ns.db.session
        HUD.Refresh()
        if btn and _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(btn) then
            showNewSessionTooltip(btn)
        end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(4.1, function()
                if view.confirmResetUntil > 0 and ns.Now() >= view.confirmResetUntil then
                    view.confirmResetUntil = 0
                    if ns.db and ns.db.hud and ns.db.hud.shown then HUD.Refresh() end
                end
            end)
        end
        return
    end
    view.confirmResetUntil = 0
    ns.Tracker.NewSession()
    if btn and _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(btn) then
        showNewSessionTooltip(btn)
    end
    if ns.L and ns.L.MSG_SESSION_RESET then
        ns.Print(ns.L.MSG_SESSION_RESET)
    end
end

local function shouldShowInstances(lockCount, run)
    local mode = ns.db and ns.db.hud and ns.db.hud.lockoutDisplay or "auto"
    if mode == "off" then return false end
    if mode == "always" or lockCount > 0 or (run and (run.active or run.pbFlash)) then return true end
    local inInst = ns.Lockouts and ns.Lockouts.GetCurrentInstance() ~= nil
    return inInst or (ns.Lockouts and ns.Lockouts.HasUnresetInstance and ns.Lockouts.HasUnresetInstance()) or false
end

function view.recordIcon(parent, time)
    local icon = UI.Unsnap(parent:CreateTexture(nil, "ARTWORK"))
    icon:SetSize(12, 12)
    icon:SetPoint("RIGHT", time, "LEFT", -4, 0)
    ns.Media.SetIcon(icon, "trophy")
    icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.82)
    return icon
end

local function applyRunIcon(f, record, isPaused, vecSize, iconSize, best)
    local host = f.runBlock or f.row2
    local lit = best and not view.lastFrameless
    if lit then
        if not f.bestLine then
            f.bestLine = UI.StateLine(host)
            f.bestLine:SetPoint("LEFT", f.runLine or f.rowRule, "LEFT")
            UI.Tint(f.bestLine, C.gold)
        end
        if f._bestAt ~= record.at then
            f._bestAt = record.at
            UI.ReflectOnce(f.bestLine)
        end
    end
    if f.bestLine then f.bestLine:SetShown(lit or false) end
    if not best and record and ns.Media.SetZone(f.runZoneIco, record.name, record.key) then
        f.runZoneIco:SetSize(iconSize, iconSize)
        local shade = isPaused and 0.72 or 1
        f.runZoneIco:SetVertexColor(shade, shade, shade, 1)
        f.runZoneIco:Show()
        if f.runIcoKey then f.runIcoKey:Show() end
        f.runVecIco:Hide()
        if f.runVecIco._farmShade then f.runVecIco._farmShade:Hide() end
        f.runIco = f.runZoneIco
        return iconSize
    end
    f.runVecIco:SetSize(vecSize, vecSize)
    ns.Media.SetIcon(f.runVecIco, best and "trophy" or "dungeon")
    UI.FloatingShade(host, f.runVecIco, view.lastFrameless)
    local col = best and C.gold or (isPaused and C.amber or C.gold)
    f.runVecIco:SetVertexColor(col[1], col[2], col[3], 1)
    f.runVecIco:Show()
    f.runZoneIco:Hide()
    if f.runIcoKey then f.runIcoKey:Hide() end
    f.runIco = f.runVecIco
    return vecSize
end

local function wireTip(btn, title, body)
    btn:HookScript("OnEnter", function(self) showTip(self, title, body) end)
    btn:HookScript("OnLeave", hideTip)
end

local function showPlayTip(btn)
    local state, L = ns.Tracker.GetSessionDotState(), ns.L
    if state == "running" then showTip(btn, L.BTN_PAUSE, L.TIP_PAUSE)
    elseif state == "paused" then
        local reason = ns.db.session.autoPauseReason
        showTip(btn, L.BTN_RESUME, reason == "outside" and L.TIP_RESUME_OUTSIDE
            or reason == "loot" and L.TIP_RESUME_LOOT or L.TIP_RESUME)
    else showTip(btn, L.BTN_START, L.TIP_START) end
end

-- ---------------------------------------------------------------------------
-- Compact Tile (Default HUD, 286px fixed width, clean obsidian chrome)
-- ---------------------------------------------------------------------------
-- A bag update can replace the shared button between clicks. Bind the
-- confirmation to one visible button and one exact stack, even after sorting.
local function sameJunk(a, b)
    return a and b and a.guid and a.guid == b.guid and a.key == b.key
        and a.bag == b.bag and a.slot == b.slot and a.stackCount == b.stackCount
end

local function clearJunk(btn)
    btn._junk, btn._confirmJunk, btn._junkUntil = nil, nil, nil
end

local function clickJunk(btn)
    local action = not UI.inCombat and ns.BagActions.GetHudAction()
    if not action or action.kind ~= "junk" or not sameJunk(btn._junk, action.item) then
        clearJunk(btn)
        HUD.Refresh()
        return
    end
    local now = ns.Now()
    if sameJunk(btn._confirmJunk, action.item) and now < btn._junkUntil then
        local target = btn._confirmJunk
        clearJunk(btn)
        hideTip()
        ns.BagActions.DropJunk(target)
        HUD.Refresh()
        return
    end
    local item = action.item
    btn._confirmJunk, btn._junkUntil = item, now + 4
    HUD.Refresh()
    ns.BagActions.ShowJunkTooltip(btn)
    C_Timer.After(4, function()
        if btn._confirmJunk == item and ns.Now() >= btn._junkUntil then
            clearJunk(btn)
            HUD.Refresh()
            if btn:IsMouseOver() then ns.BagActions.ShowJunkTooltip(btn) end
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Slim Micro Bar (~216-248px wide: 1 sleek 34px row in world, 2 tight 58px rows in instances)
-- ---------------------------------------------------------------------------
local MICRO_BASE_W = 256
local MICRO_MAX_W = 312

local measureTextW = UI.TextWidth

local RUN_SLOT_SAMPLES = {
    mmss   = { "00:00", "44:44", "88:88" },
    hhmmss = { "00:00:00", "44:44:44", "88:88:88" },
    h3mmss = { "000:00:00", "444:44:44", "888:88:88" },
    d1     = { "+0:00", "+4:44", "+8:88" },
    d2     = { "+00:00", "+44:44", "+88:88" },
    d3     = { "+0:00:00", "+4:44:44", "+8:88:88" },
    d4     = { "+00:00:00", "+44:44:44", "+88:88:88" },
}

local function clearHudMetrics(f)
    if f then
        f._zoneWidth, f._lockCount = nil, nil
        f._gphTxtW, f._unitW, f._totTxtW, f._bagTxtW, f._recordW = nil, nil, nil, nil, nil
        f._splitEst = nil
        if f.splitVal1 then f.splitVal1._splitTight = nil end
        if f.splitVal2 then f.splitVal2._splitTight = nil end
    end
    local cache = f and f._runSlotCache
    if not cache then return end
    for k in pairs(cache) do cache[k] = nil end
end

local function measureRunSlot(f, key, fallback)
    local cache = f and f._runSlotCache
    if cache and cache[key] then return cache[key] end
    local samples = RUN_SLOT_SAMPLES[key]
    local m = f and f.runMeasure
    local measured = 0
    if samples and m and m.SetText and (m.GetUnboundedStringWidth or m.GetStringWidth) then
        for i = 1, #samples do
            m:SetText(samples[i])
            local w = m.GetUnboundedStringWidth and m:GetUnboundedStringWidth() or m:GetStringWidth()
            if ns.PlainNum(w) and w > measured then measured = w end
        end
        m:SetText("")
    end
    if measured > 0 then
        local slotW = math.ceil(measured) + 2
        if cache then cache[key] = slotW end
        return slotW
    end
    return fallback
end

local function runTimeClass(elapsed)
    local s = (type(elapsed) == "number" and elapsed > 0) and math.floor(elapsed + 0.5) or 0
    if s >= 360000 then return 3 end
    if s >= 3600 then return 2 end
    return 1
end

local function runDeltaClass(deltaSec)
    local a = type(deltaSec) == "number" and math.floor(math.abs(deltaSec) + 0.5) or 0
    if a >= 36000 then return 4 end
    if a >= 3600 then return 3 end
    if a >= 600 then return 2 end
    return 1
end

local function runTimeSlotW(f, elapsed, actualW)
    local s = (ns.PlainNum(elapsed) and elapsed > 0) and math.floor(elapsed + 0.5) or 0
    local key, fallback
    if s >= 360000 then
        key, fallback = "h3mmss", 66
    elseif s >= 3600 then
        key, fallback = "hhmmss", 58
    else
        key, fallback = "mmss", 40
    end
    return math.max(measureRunSlot(f, key, fallback), actualW or 0)
end

local function runDeltaSlotW(f, deltaSec, actualW)
    local a = ns.PlainNum(deltaSec) and math.floor(math.abs(deltaSec) + 0.5) or 0
    local key, fallback
    if a >= 36000 then
        key, fallback = "d4", 64
    elseif a >= 3600 then
        key, fallback = "d3", 56
    elseif a >= 600 then
        key, fallback = "d2", 46
    else
        key, fallback = "d1", 38
    end
    return math.max(measureRunSlot(f, key, fallback), actualW or 0)
end

-- ---------------------------------------------------------------------------
-- Shared styling helpers
-- ---------------------------------------------------------------------------
local function shadeHeader(f, frameless)
    UI.FloatingShade(f.swapBtn, f.swapBtn.ico, frameless)
    UI.FloatingShade(f.winBtn, f.winBtn.ico, frameless)
    UI.FloatingShade(f.closeBtn, f.closeBtn.ico, frameless)
    UI.FloatingShade(f.head or f.row1, f.icon, frameless, f.head and "horse" or "sack")
end

local function applyFloatingLegibility(frameless)
    if view.lastFrameless == frameless then return end
    view.lastFrameless = frameless
    local cf = compactBox
    if cf then
        shadeHeader(cf, frameless)
        UI.FloatingShade(cf.head, cf.title, frameless, "wordmark")
        UI.FloatingShade(cf.gphBlock, cf.dot, frameless, "dot")
        UI.SetFloatingShadow(cf.sub, frameless)
        UI.SetFloatingLegibility(cf.clock, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.bagWarn, frameless, 13, "strong")
        cf._fitRate, cf._tightRate = nil, nil
        UI.SetFloatingLegibility(cf.gph, frameless, 28, "num")
        UI.SetFloatingLegibility(cf.gphUnit, frameless, 13, "body")
        UI.SetFloatingLegibility(cf.totalVal, frameless, 18, "num")
        UI.SetFloatingShadow(cf.totalLbl, frameless)
        UI.SetFloatingShadow(cf.readyHint, frameless)
        UI.SetFloatingShadow(cf.splitLbl1, frameless)
        UI.SetFloatingLegibility(cf.splitVal1, frameless, 13, "num")
        -- Keep tiny middot separator crisp without thick outline blob in frameless mode
        ns.Media.SetFont(cf.splitDot, 12, "strong", "")
        if frameless then
            cf.splitDot:SetShadowOffset(1, -1)
            cf.splitDot:SetShadowColor(0, 0, 0, 0.95)
        else
            cf.splitDot:SetShadowOffset(0, 0)
        end
        UI.SetFloatingShadow(cf.splitLbl2, frameless)
        UI.SetFloatingLegibility(cf.splitVal2, frameless, 13, "num")
        clearHudMetrics(cf)
        UI.SetFloatingLegibility(cf.lootTitle, frameless, 13, "strong")
        UI.SetFloatingShadow(cf.lootEmpty, frameless)
        for i = 1, #cf.lootRows do
            UI.SetFloatingLegibility(cf.lootRows[i].name, frameless, 12, "body")
            UI.SetFloatingLegibility(cf.lootRows[i].qty, frameless, 12, "num")
            UI.SetFloatingLegibility(cf.lootRows[i].val, frameless, 12, "num")
            UI.SetFloatingLegibility(cf.lootRows[i].add, frameless, 12, "num")
        end
        if cf.lootSortBtn then
            UI.SetFloatingLegibility(cf.lootRestLbl, frameless, 12, "body")
            UI.SetFloatingLegibility(cf.lootRestVal, frameless, 12, "num")
            local c = frameless and FRAMELESS_META_COL or C.text3
            UI.FloatingShade(cf.lootSortBtn, cf.lootSortBtn.ico, frameless)
            cf.lootSortBtn.tint = c
            cf.lootSortBtn.ico:SetVertexColor(c[1], c[2], c[3], 1)
        end
        if cf.lootExpandBtn and cf.lootExpandBtn.lbl then
            UI.FloatingShade(cf.lootExpandBtn, cf.lootExpandBtn.ico, frameless)
            UI.SetFloatingLegibility(cf.lootExpandBtn.lbl, frameless, 12, "strong")
        end
    end
    local mf = microBox
    if mf then
        shadeHeader(mf, frameless)
        mf._gphSize = nil
        UI.SetFloatingLegibility(mf.gphUnit, frameless, 12, "body")
        ns.Media.SetFont(mf.dotSep, 12, "strong", "")
        if frameless then
            mf.dotSep:SetShadowOffset(1, -1)
            mf.dotSep:SetShadowColor(0, 0, 0, 0.95)
        else
            mf.dotSep:SetShadowOffset(0, 0)
        end
        UI.SetFloatingLegibility(mf.total, frameless, 12, "num")
        UI.SetFloatingLegibility(mf.runFs, frameless, 12, "num")
        UI.SetFloatingLegibility(mf.runMeasure, frameless, 12, "num")
        clearHudMetrics(mf)
        UI.SetFloatingLegibility(mf.bagFs, frameless, 12, "strong")
    end
end

local function lockColor(count)
    return count >= CAP and C.emberRim or count == CAP - 1 and C.amber or C.gold
end

local function updatePips(pips, count, frameless, denied)
    if pips._lastCount == count and pips._lastFl == frameless and pips._denied == denied then return end
    pips._lastCount, pips._lastFl, pips._denied = count, frameless, denied
    local layout = count >= CAP and pips.clock or pips.row
    if not denied and pips.layout ~= layout then
        pips.layout = layout
        view.fitPips(pips)
    end
    local used = lockColor(count)
    for i = 1, CAP do
        local mark = pips[i]
        mark:SetShown(not denied)
        mark.edge:SetShown(frameless and not denied)
        if not denied then
            if i <= count then
                UI.SetColor(mark, used)
            else
                UI.SetColor(mark, frameless and C.text2 or C.edge2, frameless and 0.65 or 1)
            end
        end
    end
end

function view.buildLockStatus(f, parent, micro)
    f.lockCountFs = UI.Text(parent, micro and 12 or 13, C.text2, "num")
    f.lockMeta = UI.Text(parent, micro and 12 or 13, C.text, "strong")
    f.lockMeta:SetWordWrap(false)
    f.lockGlyph = UI.Unsnap(parent:CreateTexture(nil, "ARTWORK"))
    local size = micro and 14 or 16
    f.lockGlyph:SetSize(size, size)
    f.pips = makePips(parent, micro)
    if not micro then f.lockGlyph:SetPoint("LEFT", parent, "TOPLEFT", 2, -18) end
end

local function makeLockClock(parent, micro)
    local clock = CreateFrame("Frame", nil, parent)
    clock.estimate = UI.Text(clock, micro and 12 or 14, C.text2, "strong")
    ns.Media.SetText(clock.estimate, ns.isKorean and "약" or "~")
    clock.digits = {}
    for i = 1, 5 do
        clock.digits[i] = UI.Text(clock, micro and 14 or 18, C.text, "num")
    end
    ns.Media.SetText(clock.digits[3], ":")
    return clock
end

-- Each digit owns its centre even in proportional fonts. Measure custom
-- faces only when laying out the clock, never during the countdown.
local function fitLockClock(clock, parent, micro, fl)
    local size = micro and 14 or 18
    local step = micro and (ns.isKorean and 8 or 9) or 11
    local colon = micro and 5 or 6
    local prefix = ns.isKorean and (micro and 12 or 14) or (micro and 8 or 9)
    local digits = clock.digits
    if ns.Media.HudFontPath() then
        prefix = measureTextW(clock.estimate, prefix)
        local sample = digits[1]
        repeat
            ns.Media.SetFont(sample, size, "num")
            step = 0
            for i = 0, 9 do
                ns.Media.SetText(sample, tostring(i))
                step = math.max(step, measureTextW(sample, 8))
            end
            ns.Media.SetText(sample, ":")
            colon = measureTextW(sample, 5)
            if prefix + 1 + 4 * step + colon <= (micro and 51 or 80) or size <= 12 then break end
            size = size - 2
        until false
        sample._digit, clock.seconds = nil, nil
    end
    local x = prefix + 1
    clock.estimate:ClearAllPoints()
    clock.estimate:SetPoint("RIGHT", clock, "LEFT", prefix, 0)
    UI.SetFloatingShadow(clock.estimate, fl)
    for i, fs in ipairs(digits) do
        local width = i == 3 and colon or step
        UI.SetFloatingLegibility(fs, fl, size, "num")
        fs:ClearAllPoints()
        fs:SetPoint("CENTER", clock, "LEFT", x + width / 2, 0)
        x = x + width
    end
    clock:SetSize(x, 20)
    clock:ClearAllPoints()
    if micro then
        clock:SetPoint("RIGHT", parent, "RIGHT", -29, 0)
    else
        clock:SetPoint("RIGHT", parent, "TOPLEFT", math.max(88, 24 + x), -18)
    end
    return x
end

local function setDigit(fs, value)
    if fs._digit ~= value then
        fs._digit = value
        ns.Media.SetText(fs, tostring(value))
    end
end

local function tickLockClock(clock, wait)
    local seconds = math.floor(wait + 0.5)
    if clock.seconds == seconds then return end
    clock.seconds = seconds
    -- Keep the first second of a full hour in the same four cells (60:00).
    local digits = clock.digits
    setDigit(digits[1], math.floor(seconds / 600))
    setDigit(digits[2], math.floor(seconds / 60) % 10)
    setDigit(digits[4], math.floor(seconds / 10) % 6)
    setDigit(digits[5], seconds % 10)
end

function view.updateLockStatus(f, count, nextIn, fl)
    local full = count >= CAP
    local denied = full and not nextIn
    local timed = full and not denied
    if f._lockCount == count and f._lockDenied == denied and f._lockFl == fl then
        if timed then tickLockClock(f.lockClock, nextIn) end
        return
    end
    f._lockCount, f._lockDenied, f._lockFl = count, denied, fl
    local micro = f.pipBox ~= nil
    local parent = f.pipBox or f.lockBlock
    local counter, label, icon = f.lockCountFs, f.lockMeta, f.lockGlyph
    local color = denied and C.emberRim or count == CAP - 1 and C.amber or C.text2
    UI.SetFloatingLegibility(counter, fl, micro and 12 or (denied and 14 or 13), "num")
    ns.Media.SetText(counter, ("%d/%d"):format(count, CAP))
    counter:SetTextColor(color[1], color[2], color[3], 1)
    counter:ClearAllPoints()
    updatePips(f.pips, count, fl, denied)
    UI.ShowWhen(label, denied)
    if f.lockClock then UI.ShowWhen(f.lockClock, timed) end
    if not timed then
        f._lockIconWidth = nil
        UI.ShowWhen(icon, false)
        UI.FloatingShade(parent, icon, false)
    end
    if not full then
        if micro then
            counter:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
            f._lockWidth = math.max(80, CAP * MICRO_MARKS.step + 4 + measureTextW(counter, 22))
        else
            counter:SetPoint("LEFT", parent, "TOPLEFT", 2, -18)
        end
        return
    end
    if denied then
        counter:SetPoint("LEFT", parent, "LEFT", micro and 0 or 2, 0)
        local x = math.max(micro and 0 or 37, measureTextW(counter) + (micro and 7 or 10))
        UI.SetFloatingLegibility(label, fl, micro and 12 or 13, "strong")
        ns.Media.SetText(label, micro and ns.L.DENIED_BRIEF or ns.L.START_DENIED)
        if micro then
            f._lockWidth = math.max(80, x + measureTextW(label))
        elseif x + measureTextW(label) > 166 then
            ns.Media.SetFont(label, 12, "strong")
            if x + measureTextW(label) > 166 then ns.Media.SetText(label, ns.L.DENIED_BRIEF) end
        end
        label:ClearAllPoints()
        label:SetPoint("LEFT", parent, "LEFT", x, 0)
        return
    end
    if micro then
        counter:SetPoint("CENTER", parent, "RIGHT", -12, 4)
    else
        counter:SetPoint("CENTER", parent, "TOPLEFT", 137, -13)
    end
    ns.Media.SetIcon(icon, "lock")
    UI.Tint(icon, C.emberRim)
    f.lockClock = f.lockClock or makeLockClock(parent, micro)
    local width = fitLockClock(f.lockClock, parent, micro, fl)
    tickLockClock(f.lockClock, nextIn)
    if micro then
        icon:ClearAllPoints()
        icon:SetPoint("RIGHT", f.lockClock, "LEFT", -4, 0)
        f._lockWidth = math.max(80, 29 + width)
        f._lockIconWidth = 29 + width + 18
    else
        UI.ShowWhen(icon, true)
        UI.FloatingShade(parent, icon, fl)
    end
end

-- The star says that part of the value still depends on the auction house.
local function totalText(shownTotal, stats, wholeGold)
    local txt = wholeGold and shownTotal >= 10000 and ns.FormatGoal(math.floor(shownTotal / 10000))
        or ns.FormatGold(shownTotal, true)
    return stats.ahEstCopper > 0 and txt .. "*" or txt
end

local function styleResetButton(btn, isMicro, frameless, lockCount, nextFreeIn, knownInside)
    local L = ns.L
    local ok = ns.Lockouts.CanReset(false, lockCount, nextFreeIn, knownInside)
    btn:SetSoftDisabled(not ok)
    if isMicro then
        btn:SetIcon("reset")
        if ok then
            btn:SetPalette(C.stone2, frameless and 0 or 0.88, C.edge2, C.text3, C.text, C.white, frameless and 0 or 0.90)
        end
        btn:SetFrameless(frameless)
    else
        btn:SetAction("reset", L.RESET_BTN)
        if ok then
            btn:SetPalette(C.stone2, C.stone3, C.edge2, C.text3, C.text, C.text2, 0.90)
        end
        btn:SetFrameless(frameless)
    end
    return ok
end

-- "33% · ~48m": how far, and how long at the current rate.
local function goalProgress(pct, minutes)
    if not minutes then return ("%d%%"):format(pct) end
    return ("%d%% · ~%s"):format(pct, ns.FormatMinutes(minutes))
end

local function getHudAction(cfg)
    if UI.inCombat then return nil end
    if ns.BagActions and ns.BagActions.GetHudAction then
        return ns.BagActions.GetHudAction()
    elseif cfg.showDisenchant then
        local deQ, deGain = ns.Disenchant.GetQueue()
        if #deQ > 0 then
            return { kind = "disenchant", item = deQ[1], count = #deQ, gain = deGain }
        end
    end
    return nil
end

local function syncHudActionButton(f, hudAct, frameless)
    local L = ns.L
    if hudAct and hudAct.kind == "junk" then
        if deBtn and not UI.InputLocked() then ns.Disenchant.HideSecureOverlay(deBtn) end
        local junkIco = (hudAct.item and hudAct.item.icon)
            or (ns.Media and ns.Media.ICON_JUNK)
            or "Interface\\Icons\\INV_Misc_Bag_08"
        local val = (hudAct.item and hudAct.item.totalValue) or 0
        local btn, item = f.junkBtn, hudAct.item
        local changed = not sameJunk(btn._junk, item)
        if not sameJunk(btn._confirmJunk, item) or ns.Now() >= btn._junkUntil then
            clearJunk(btn)
        end
        btn._junk = item
        -- Armed, the next click deletes: calm dark surface with a crisp red edge.
        if btn._confirmJunk then
            btn:SetPalette(C.emberBg, C.emberBgHover, C.ember, C.emberRim, C.text, C.emberRim, 0.95)
        else
            btn:SetPalette(C.stone2, C.stone3, C.edge, C.text3, C.text, C.text2, 0.80, 0.90)
        end
        btn:SetFrameless(frameless and not btn._confirmJunk)
        local label, value, color = L.HUD_DROP_JUNK_NAME, ns.FormatGold(val, true), UI.MoneyColorNum(val, false)
        if btn._confirmJunk then
            label = (item.stackCount or 1) .. "× " .. (item.name or item.link)
            value, color = L.JUNK_CONFIRM, C.emberRim
        end
        local changedAction = btn:SetItemAction(junkIco, label, value, color)
        local bw = f.junkBtn.GetWidth and f.junkBtn:GetWidth() or 0
        if changedAction or f.junkBtn._lastLayoutW ~= bw then
            f.junkBtn._lastLayoutW = bw
            f.junkBtn:RefreshLayout()
        end
        f.junkBtn:Show()
        if changed and _G.GameTooltip and _G.GameTooltip:IsOwned(btn) then ns.BagActions.ShowJunkTooltip(btn) end
    elseif hudAct and hudAct.kind == "disenchant" then
        f.junkBtn:Hide()
        if deBtn then
            local countStr = ("%d×"):format(hudAct.count)
            local gainStr = "+" .. ns.FormatGold(hudAct.gain or 0, true)
            ns.Disenchant.SyncSecureOverlay(deBtn, f.deSlot, true, "MEDIUM",
                L.DE_BTN_NAME, gainStr, UI.MoneyColorNum(hudAct.gain or 0, true), frameless, countStr)
        end
    elseif hudAct and (hudAct.kind == "open" or hudAct.kind == "combine") then
        f.junkBtn:Hide()
        if deBtn then
            if hudAct.spec then hudAct.spec.frameless = frameless and true or false end
            ns.Disenchant.SyncSecureMacro(deBtn, f.deSlot, true, "MEDIUM", hudAct.spec)
        end
    else
        f.junkBtn:Hide()
        if deBtn and not UI.InputLocked() then ns.Disenchant.HideSecureOverlay(deBtn) end
    end
end

-- Tooltips always work. While clicks pass through, a frame only notices the mouse and leaves every button to the game.
local function hoverMouse(frame, clicks)
    frame:SetMouseMotionEnabled(true)
    frame:SetMouseClickEnabled(clicks)
    if not clicks and frame.light then clearTarget(frame) end
end

function HUD.ApplyCombatMouse()
    if not root or not ns.db then return end
    local pass = UI.inCombat
    if view.lastMousePass == pass then return end
    view.lastMousePass = pass
    local on = not pass
    -- The small buttons and the wheel over the list stay usable mid-fight (pure non-secure Lua frames, zero combat
    -- taint). The surface between them passes clicks on, so turning the camera or picking a target never gets stuck.
    root:EnableMouse(on)
    if compactBox then
        hoverMouse(compactBox.gphBlock, on)
        hoverMouse(compactBox.runBlock, on)
        hoverMouse(compactBox.goalRow, on)
        hoverMouse(compactBox.junkBtn, on)
        if compactBox.lockTipHit then
            hoverMouse(compactBox.lockTipHit, on)
            hoverMouse(compactBox.resetBtn, on)
        end
        compactBox.lootBlock:EnableMouse(on)
        for i = 1, #compactBox.lootRows do hoverMouse(compactBox.lootRows[i], on) end
    end
    if microBox then
        for _, frame in ipairs({ microBox.gphHit, microBox.runHit, microBox.bagHit, microBox.pipBox,
            microBox.junkBtn, microBox.resetBtn }) do hoverMouse(frame, on) end
    end
end

-- Both modes share one overlay. A resize may settle after the mode changed.
local function syncAfterResize()
    root._overlayResyncPending = false
    if not built or not root:IsShown() or UI.inCombat then return end
    local cfg = ns.db.hud
    syncHudActionButton(cfg.mode == "micro" and microBox or compactBox, getHudAction(cfg), cfg.frameless == true)
end

function view.finishLayout(f, w, h, action, floating, showAction)
    local changed = w ~= root._lastW or h ~= root._lastH
    if f._lastW ~= w or f._lastH ~= h then
        f._lastW, f._lastH = w, h
        f:SetSize(w, h)
    end
    if changed then
        root._lastW, root._lastH = w, h
        root:SetSize(w, h)
    end
    local other = compactBox
    if f == compactBox then other = microBox end
    if other and other.junkBtn:IsShown() then other.junkBtn:Hide() end
    syncHudActionButton(f, action, floating)
    if changed and showAction and C_Timer and C_Timer.After and not root._overlayResyncPending then
        root._overlayResyncPending = true
        C_Timer.After(0, syncAfterResize)
    end
end

local function tickHUD(now, knownInside)
    local cfg = ns.db.hud
    if not cfg.shown then
        return not hudCache.shown
    end
    local fl = cfg.frameless and true or false
    local scale = cfg.scale or 1.0
    if not hudCache.valid or not hudCache.shown or hudCache.mode ~= cfg.mode
        or hudCache.frameless ~= fl or hudCache.scale ~= scale then
        return false
    end
    -- Another addon can rescale the whole UI without an event.
    if ((root.GetEffectiveScale and root:GetEffectiveScale()) or scale) ~= lastEffScale then return false end
    if view.lit and (cfg.frameless or not cfg.shown or (cfg.bgAlpha or 0.9) < 0.4) then clearTarget(view.lit) end
    if confirmSession and (confirmSession ~= ns.db.session or cfg.mode == "micro" or view.confirmResetUntil == 0) then
        return false
    end
    if (now < view.confirmResetUntil) ~= hudCache.confirming then return false end
    local activeBox = (cfg.mode == "micro") and microBox or compactBox
    if activeBox and activeBox.junkBtn and activeBox.junkBtn._confirmJunk
        and not UI.inCombat and now >= (activeBox.junkBtn._junkUntil or 0) then
        return false
    end
    if hudCache.combineCooling
        or (ns.BagActions and ns.BagActions.HasCombineCooldown and ns.BagActions.HasCombineCooldown()) then
        local combineSig = ns.BagActions and ns.BagActions.GetCombineTickSig and ns.BagActions.GetCombineTickSig() or ""
        if combineSig ~= hudCache.combineSig then
            if hudCache.combineCooling and combineSig:sub(1, 9) == "cooldown:" and not UI.inCombat then
                hudCache.combineSig = combineSig
                syncHudActionButton(activeBox, getHudAction(cfg), fl)
            else
                return false
            end
        end
    end

    local running, elapsed, gph, netGph, gross, net, hasData, ahEst, autoPause = ns.Tracker.GetLiveRates(now)
    local firstRate = elapsed >= 60 and hudCache.elapsed < 60
    if running ~= hudCache.running or hasData ~= hudCache.hasData or autoPause ~= hudCache.autoPause
        or gross ~= hudCache.gross or net ~= hudCache.net or ahEst ~= hudCache.ahEst then
        return false
    end

    local lockSlots, lockCount, _, nextFreeIn, denied = ns.Lockouts.GetSlots(now)
    local unreset = ns.Lockouts.HasUnresetInstance(now)
    if lockCount ~= hudCache.lockCount or #lockSlots ~= hudCache.lockLen
        or denied ~= hudCache.denied or unreset ~= hudCache.unreset then
        return false
    end

    local runActive, runElapsed, runPb, runDelta, runPaused, pbFlash, runKey = ns.Tracker.GetLiveRunClock(now)
    local recap = cfg.showRunTimer and ns.RunReview.Latest(now) or nil
    if runActive ~= hudCache.runActive or runPaused ~= hudCache.runPaused or runKey ~= hudCache.runKey
        or runPb ~= hudCache.runPb or pbFlash ~= hudCache.pbFlash or recap ~= hudCache.recap then
        return false
    end

    local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
    local shownGph = useNet and netGph or gph
    if firstRate then
        local unit = ns.L.GPH_SUFFIX .. (ahEst > 0 and "*" or "")
        if cfg.mode == "micro" then
            microBox.gphUnit:SetText(unit)
            microBox._unitStr = unit
            local uw = measureTextW(microBox.gphUnit, 14)
            microBox._unitW = uw
            hudCache.microUnitW = uw
            microBox._gphTxtW = nil
        else
            compactBox.gphUnit:SetText(unit)
            compactBox._unitStr = unit
            UI.ShowWhen(compactBox.totalVal, cfg.showSessionTotal)
        end
        hudCache.shownGph, hudCache.gphKey, hudCache.gphStr = nil, nil, nil
    end
    if cfg.mode == "micro" then
        if (running or hasData or autoPause) and elapsed < 60 and elapsed ~= hudCache.elapsed then
            hudCache.elapsed = elapsed
            local dStr = UI.TickDuration(elapsed, false)
            microBox.gph:SetText(dStr)
            microBox._gphStr = dStr
            microBox._gphTxtW = nil
        end
        hudCache.elapsed = elapsed
        if shownGph ~= hudCache.shownGph then
            hudCache.shownGph = shownGph
            local gphKey = UI.GphDisplayKey(shownGph)
            if gphKey ~= hudCache.gphKey then
                local gphStr = UI.TickGPH(shownGph, gphKey)
                local prevLen = hudCache.gphStr and #hudCache.gphStr
                microBox.gph:SetText(gphStr)
                microBox._gphStr = gphStr
                local isLiveOrData = running or hasData
                local gc = (isLiveOrData and shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
                if gc ~= hudCache.gphCol then
                    hudCache.gphCol = gc
                    microBox._gphCol = gc
                    microBox.gph:SetTextColor(gc[1], gc[2], gc[3], 1)
                end
                local gphTxtW = microBox._gphTxtW
                if not gphTxtW or #gphStr ~= prevLen or ns.Media.HudFontPath() ~= nil then
                    gphTxtW = measureTextW(microBox.gph, 24)
                    microBox._gphTxtW = gphTxtW
                end
                local gphW = gphTxtW + 1 + (hudCache.microUnitW or 14)
                local totSlotW = hudCache.microTotSlotW or 0
                local row1MinW = 66 + gphW + totSlotW + 10 + 76
                local rawW = math.max(MICRO_BASE_W, row1MinW, hudCache.microRow2MinW or 0)
                local newW = math.min(MICRO_MAX_W, math.ceil(rawW / 8) * 8)
                local availTotW = math.max(24, newW - (66 + gphW + 14 + 10 + 76))
                local needsClamp = hudCache.microShowTot and (((hudCache.microTotW or 0) - 14) > availTotW)
                if newW ~= hudCache.microW or needsClamp or hudCache.microTotClamped then
                    return false
                end
                if gphW ~= hudCache.microGphW then
                    hudCache.microGphW = gphW
                    microBox._gphHitW = gphW + totSlotW + 6
                    microBox.gphHit:SetWidth(microBox._gphHitW)
                end
                hudCache.gphKey, hudCache.gphStr = gphKey, gphStr
            end
        end
        if hudCache.showRun and runActive and not recap and runElapsed ~= hudCache.runElapsed then
            microBox.runFs:SetText(UI.TickDuration(runElapsed, false))
            local tc = runTimeClass(runElapsed)
            if tc ~= hudCache.runTimeClass then
                local slotW = runTimeSlotW(microBox, runElapsed, measureTextW(microBox.runFs, 40))
                if slotW ~= hudCache.runTimeSlotW then return false end
                hudCache.runTimeClass = tc
            end
            hudCache.runElapsed = runElapsed
        end
        if hudCache.showInst and cfg.showResetBtn then
            local canR = ns.Lockouts.CanReset(false, lockCount, nextFreeIn, knownInside)
            if canR ~= hudCache.canReset then
                hudCache.canReset = styleResetButton(microBox.resetBtn, true, fl, lockCount, nextFreeIn, knownInside)
            end
        end
    else
        if running and elapsed ~= hudCache.elapsed then
            hudCache.elapsed = elapsed
            local cStr = UI.TickDuration(elapsed, true)
            compactBox._clockStr = cStr
            compactBox.clock:SetText(cStr)
        end
        if shownGph ~= hudCache.shownGph then
            hudCache.shownGph = shownGph
            local gphKey = UI.GphDisplayKey(shownGph)
            if gphKey ~= hudCache.gphKey then
                hudCache.gphKey = gphKey
                local gphStr = UI.TickGPH(shownGph, gphKey)
                if gphStr ~= compactBox._gphStr then
                    compactBox._gphStr = gphStr
                    hudCache.gphStr = gphStr
                    compactBox.gph:SetText(gphStr)
                end
                view.fitRate(compactBox, fl)
                local isLiveOrData = running or hasData
                local gc = (isLiveOrData and shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
                if gc ~= compactBox._gphCol then
                    hudCache.gphCol = gc
                    view.colorRate(compactBox, gc)
                end
            end
            if (cfg.goldGoal or 0) > 0 then
                local minutes = ns.GoalMinutes(useNet and net or gross, shownGph)
                if minutes ~= hudCache.goalMinutes then
                    hudCache.goalMinutes = minutes
                    local gp = goalProgress(hudCache.goalPct, minutes)
                    compactBox._goalPctTxt = gp
                    compactBox.goalPct:SetText(gp)
                end
            end
        end
        if hudCache.showRun and runActive and runElapsed ~= hudCache.runElapsed then
            compactBox.runTime:SetText(UI.TickDuration(runElapsed, false))
            local tc = runTimeClass(runElapsed)
            if tc ~= hudCache.runTimeClass then
                local timeSlotW = runTimeSlotW(compactBox, runElapsed, measureTextW(compactBox.runTime, 40))
                if timeSlotW ~= hudCache.runTimeSlotW then return false end
                hudCache.runTimeClass = tc
            end
            if runPb then
                view.showPace(compactBox, runElapsed, runPb, runPaused, fl)
                local deltaSec = runDelta or 0
                local deltaStr = ns.FormatDelta(deltaSec)
                if deltaStr ~= hudCache.runDeltaStr then
                    compactBox.runDelta:SetText(deltaStr)
                    local dcClass = runDeltaClass(deltaSec)
                    if dcClass ~= hudCache.runDeltaClass then
                        local deltaSlotW = runDeltaSlotW(compactBox, deltaSec, measureTextW(compactBox.runDelta, 38))
                        if deltaSlotW ~= hudCache.runDeltaSlotW then return false end
                        hudCache.runDeltaClass = dcClass
                    end
                    hudCache.runDeltaStr = deltaStr
                end
                local dc = runPaused and C.amber or (deltaSec == 0 and C.text2 or (runElapsed <= runPb and C.okText or C.amber))
                if dc ~= hudCache.runDeltaCol then
                    hudCache.runDeltaCol = dc
                    compactBox.runDelta:SetTextColor(dc[1], dc[2], dc[3], 1)
                end
            end
            hudCache.runElapsed = runElapsed
        end
        if hudCache.showInst and cfg.showResetBtn then
            local canR = ns.Lockouts.CanReset(false, lockCount, nextFreeIn, knownInside)
            if canR ~= hudCache.canReset then
                hudCache.canReset = styleResetButton(compactBox.resetBtn, false, fl, lockCount, nextFreeIn, knownInside)
            end
        end
    end
    if hudCache.showInst and lockCount >= CAP and nextFreeIn then
        tickLockClock(activeBox.lockClock, nextFreeIn)
    end
    return true
end

function HUD.IsReady()
    return built
end

function HUD.NeedsClock()
    return built and (view.confirmResetUntil > 0 or hudCache.combineCooling or ns.BagActions.HasCombineCooldown())
end

ns.On("SESSION_RELEASED", function()
    statsBuf, runBuf = {}, {}
    confirmSession, view.confirmResetUntil = nil, 0
end)

-- Only the shared root and secure overlay must exist before a pull.
-- Both layouts contain ordinary frames and can be opened in combat.
local function ensureLayout(micro)
    if micro then
        if microBox then return end
        microBox = view.buildMicro(root)
    else
        if compactBox then return end
        compactBox = view.buildCompact(root)
        view.compact = compactBox
    end
    lastEffScale, view.lastFrameless, view.lastMousePass = nil, nil, nil
end

function HUD.Refresh(clockOnly, now, knownInside, lootOnly)
    if not built or not ns.db then return end
    local t = now or ns.Now()
    if view.confirmResetUntil > 0 and t >= view.confirmResetUntil then view.confirmResetUntil = 0 end
    if hudDirty then
        hudDirty = false
        if clockOnly then
            clockOnly = false
            lootOnly = hudLootOnly
        end
        hudLootOnly = true
    end
    if clockOnly and tickHUD(t, knownInside) then return end
    local cfg = ns.db.hud
    if view.lit and (cfg.frameless or not cfg.shown or (cfg.bgAlpha or 0.9) < 0.4) then clearTarget(view.lit) end
    if confirmSession and (confirmSession ~= ns.db.session or not cfg.shown or cfg.mode == "micro" or view.confirmResetUntil == 0) then
        confirmSession, view.confirmResetUntil = nil, 0
    end
    local stats = ns.Tracker.FillStats and ns.Tracker.FillStats(statsBuf, t) or ns.Tracker.GetStats(t)
    view.checkGoldGoalAlert(stats)
    root:SetShown(cfg.shown and true or false)
    if not cfg.shown then
        hudCache.valid, hudCache.shown = false, false
        ns.LootTip.Hide()
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
        return
    end

    local isMicro = cfg.mode == "micro"
    ensureLayout(isMicro)
    local scale = cfg.scale or 1.0
    if root._lastScale ~= scale then
        root._lastScale = scale
        root:SetScale(scale)
    end
    local effScale = (root.GetEffectiveScale and root:GetEffectiveScale()) or scale
    local floating = cfg.frameless and true or false
    local scaleChanged = effScale ~= lastEffScale
    if scaleChanged or floating ~= view.lastFrameless then
        lootOnly = false
        lastEffScale = effScale
        if scaleChanged then
            ns.Media.Refit()
            if compactBox and compactBox.pips then view.fitPips(compactBox.pips) end
            if microBox and microBox.pips then view.fitPips(microBox.pips) end
            if compactBox then ns.Media.SetHeader(root, compactBox.icon, compactBox.title, "compact") end
            if microBox then ns.Media.SetHeader(root, microBox.icon, nil, "micro") end
        end
        clearHudMetrics(compactBox)
        clearHudMetrics(microBox)
        applyFloatingLegibility(floating)
    end
    HUD.ApplyCombatMouse()

    local run = ns.Tracker.FillRunState and ns.Tracker.FillRunState(runBuf, t) or ns.Tracker.GetRunState(t)
    local lockSlots, lockCount, _, nextFreeIn, denied = ns.Lockouts.GetSlots(t)

    if microBox then microBox:SetShown(isMicro) end
    if compactBox then compactBox:SetShown(not isMicro) end
    if isMicro or not cfg.showLootTicker then ns.LootTip.Hide() end

    -- A burst can change values, bag actions and available space without
    -- changing the clock drawn by the last event or the one-second tick.
    local burst = lootOnly and hudCache.valid and hudCache.mode == cfg.mode
    local sameRun = burst and cfg.showRunTimer and hudCache.showRun and run.active and hudCache.runActive
        and hudCache.runName == run.name and hudCache.runKey == run.key
        and hudCache.runElapsed == run.elapsed and hudCache.runPb == run.pb and hudCache.runPaused == run.paused
    if isMicro then
        view.layoutMicro(microBox, stats, run, lockCount, nextFreeIn, t, sameRun)
    else
        view.layoutCompact(compactBox, stats, run, lockCount, nextFreeIn, t, sameRun, burst)
    end
    hudCache.valid = true
    hudCache.shown = true
    hudCache.mode = cfg.mode
    hudCache.frameless = floating
    hudCache.scale = scale
    hudCache.confirming = t < view.confirmResetUntil
    hudCache.running = stats.running
    hudCache.hasData = stats.hasData
    hudCache.autoPause = stats.autoPauseReason
    hudCache.elapsed = stats.elapsed
    hudCache.gross = stats.gross
    hudCache.net = stats.net
    hudCache.ahEst = stats.ahEstCopper
    hudCache.lockCount = lockCount
    hudCache.lockLen = #lockSlots
    hudCache.denied = denied
    hudCache.unreset = ns.Lockouts.HasUnresetInstance(t)
    hudCache.runActive = run.active
    hudCache.runPaused = run.paused and true or false
    hudCache.runKey = run.key
    hudCache.runName = run.name
    hudCache.runPb = run.pb
    hudCache.pbFlash = run.pbFlash
    hudCache.combineSig = ns.BagActions and ns.BagActions.GetCombineTickSig and ns.BagActions.GetCombineTickSig() or ""
    hudCache.combineCooling = hudCache.combineSig:sub(1, 9) == "cooldown:"
    if not isTopAnchor(cfg.point, cfg.relPoint) then
        normalizeRootAnchor(true, false)
    end
end

function HUD.SetShown(shown)
    if not ns.db then return end
    ns.db.hud.shown = shown and true or false
    if not ns.db.hud.shown and ns.ItemRules and ns.ItemRules.HideHUDPopover then
        ns.ItemRules.HideHUDPopover()
    end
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
    if mode == "micro" and ns.ItemRules and ns.ItemRules.HideHUDPopover then
        ns.ItemRules.HideHUDPopover()
    end
    ns.Emit("HUD_CHANGED")
end

function HUD.SwapMode()
    if not ns.db then return end
    HUD.SetMode(ns.db.hud.mode == "micro" and "compact" or "micro")
end

function HUD.GetJunkButton()
    if ns.db and ns.db.hud and ns.db.hud.mode == "micro" then
        return microBox and microBox.junkBtn or nil
    end
    return compactBox and compactBox.junkBtn or nil
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local cfg = ns.db.hud
    root = CreateFrame("Frame", "HIVEFarmHUD", UIParent)
    root._farmHudFont = true
    view.root = root
    root:SetFrameStrata("MEDIUM")
    root:SetPoint(cfg.point or "TOPRIGHT", UIParent, cfg.relPoint or "TOPRIGHT", cfg.x or -36, cfg.y or -220)

    UI.MakeDraggable(root, function()
        return ns.db and ns.db.hud.locked
    end, function()
        if not ns.db then return end
        normalizeRootAnchor(true, true)
        HUD.Refresh()
    end, function()
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
    end)

    deBtn = ns.Disenchant.CreateSecureButton("HIVEFarmHUDDisenchantBtn", TILE_W - 20, 26, true)
    built = true

    HUD.Refresh()
end

ns.On("LOGIN_UI", function()
    build()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        if root then root:StopMovingOrSizing() end
        closeGoalEditor(compactBox)
        closeGoalEditor(microBox)
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if not deBtn then deBtn = ns.Disenchant.CreateSecureButton("HIVEFarmHUDDisenchantBtn", TILE_W - 20, 26, true) end
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
end)

ns.On("FONTS_CHANGED", function()
    if not built then return end
    if compactBox then
        for i = 1, #compactBox.lootRows do
            compactBox.lootRows[i]._cQty = nil
            compactBox.lootRows[i]._nameW = nil
        end
        compactBox._lootRest = nil
        compactBox._fitRate = nil
        compactBox._zoneWidth = nil
        if compactBox.playBtn and compactBox.playBtn.RefreshLayout then compactBox.playBtn:RefreshLayout() end
        if compactBox.newBtn and compactBox.newBtn.RefreshLayout then compactBox.newBtn:RefreshLayout() end
        if compactBox.resetBtn and compactBox.resetBtn.RefreshLayout then compactBox.resetBtn:RefreshLayout() end
        if compactBox.junkBtn and compactBox.junkBtn.RefreshLayout then compactBox.junkBtn:RefreshLayout() end
    end
    if microBox then
        microBox._gphSize = nil
        microBox._recordStart = nil
        microBox._recordTime = nil
        if microBox.playBtn and microBox.playBtn.RefreshLayout then microBox.playBtn:RefreshLayout() end
        if microBox.resetBtn and microBox.resetBtn.RefreshLayout then microBox.resetBtn:RefreshLayout() end
        if microBox.junkBtn and microBox.junkBtn.RefreshLayout then microBox.junkBtn:RefreshLayout() end
    end
    if deBtn then deBtn._specReady = nil end
    clearHudMetrics(compactBox)
    clearHudMetrics(microBox)
    HUD.Refresh()
end)

local function flushHUD()
    hudQueued = false
    if not hudDirty then return end
    local lootOnly = hudLootOnly
    hudDirty, hudLootOnly = false, true
    if built and ns.db and ns.db.hud.shown then
        HUD.Refresh(false, nil, nil, lootOnly)
    end
end

ns.On("TRACKER_UPDATED", function(reason)
    if not ns.db.hud.shown then return view.checkGoldGoalAlert() end
    if reason == "loot" or reason == "money" or reason == "itemData" then
        view.checkGoldGoalAlert()
        hudDirty = true
        hudLootOnly = hudLootOnly and (reason == "loot" or reason == "money")
        if not hudQueued then
            if C_Timer and type(C_Timer.After) == "function" then
                hudQueued = true
                C_Timer.After(0, flushHUD)
            else
                flushHUD()
            end
        end
        return
    end
    HUD.Refresh(false, nil, nil, false)
end)
ns.On("LOCKOUTS_CHANGED", function() HUD.Refresh() end)
local function refreshBagActions()
    if ns.db.hud.shown then HUD.Refresh() end
end
ns.On("DISENCHANT_UPDATED", refreshBagActions)
ns.On("BAG_CONTEXT_CHANGED", refreshBagActions)
ns.On("BAG_ACTIONS_UPDATED", refreshBagActions)
ns.On("HUD_CHANGED", function()
    local cfg = ns.db.hud
    -- Never commit a hidden draft over a goal just set elsewhere.
    if compactBox and compactBox.goalEdit and (not cfg.shown or cfg.mode == "micro"
        or compactBox.goalEdit._initialGoal ~= cfg.goldGoal) then closeGoalEditor(compactBox) end
    if microBox and microBox.goalEdit and (not cfg.shown or cfg.mode ~= "micro"
        or microBox.goalEdit._initialGoal ~= cfg.goldGoal) then closeGoalEditor(microBox) end
    HUD.Refresh()
end)

-- Shared drawing, input and tooltip helpers.
view.CAP = CAP
view.FRAMELESS_META_COL = FRAMELESS_META_COL
view.MICRO_BASE_W = MICRO_BASE_W
view.MICRO_MAX_W = MICRO_MAX_W
view.TILE_W = TILE_W
view.applyRunIcon = applyRunIcon
view.clearJunk = clearJunk
view.clickJunk = clickJunk
view.getHudAction = getHudAction
view.goalProgress = goalProgress
view.handleNewSessionClick = handleNewSessionClick
view.hideTip = hideTip
view.hoverMouse = hoverMouse
view.hudCache = hudCache
view.makePips = makePips
view.resetTooltip = resetTooltip
view.runDeltaClass = runDeltaClass
view.runDeltaSlotW = runDeltaSlotW
view.runTimeClass = runTimeClass
view.runTimeSlotW = runTimeSlotW
view.shouldShowInstances = shouldShowInstances
view.showGoalTooltip = showGoalTooltip
view.showGphTooltip = showGphTooltip
view.showLockoutTooltip = showLockoutTooltip
view.showNewSessionTooltip = showNewSessionTooltip
view.showPlayTip = showPlayTip
view.showRunTooltip = showRunTooltip
view.showTip = showTip
view.startRootDrag = startRootDrag
view.stopRootDrag = stopRootDrag
view.styleResetButton = styleResetButton
view.totalText = totalText
view.updatePips = updatePips
view.wireTip = wireTip
