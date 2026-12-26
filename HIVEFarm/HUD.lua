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
local TOAST_W = 392

local root, compactBox, microBox, deBtn, dropToast
local view = {}
HUD.View = view
local built = false
view.inCombat = false
local confirmSession
view.confirmResetUntil = 0
local lastEffScale = nil
local dropQueue = {}
local dropShowing = false
local dropShownAt = 0
local dropStopping = false
local PLAY_HOVER_OK = { 0.11, 0.27, 0.18 }
local FRAMELESS_META_COL = { 0.82, 0.86, 0.92 }
local TOAST_QCOL = { 0, 0, 0 }
local statsBuf, runBuf = {}, {}
local hudCache = {}

local function makePipTrack(parent, w, h, bdAlpha, pt, relTo, relPt, x, y)
    local bg = parent:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(w, h)
    bg:SetPoint(pt, relTo, relPt, x, y)
    UI.SetColor(bg, C.void, 0.90)
    local bd = UI.RectBorder(parent, bg, C.edge, bdAlpha)
    local fill = parent:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)
    fill._bg = bg
    fill._bd = bd
    fill._bdAlpha = bdAlpha
    fill._track = {
        _shown = true,
        SetShown = function(self, v)
            local nv = v and true or false
            if self._shown == nv then return end
            self._shown = nv
            bg:SetShown(nv)
            bd:SetShown(nv)
            fill:SetShown(nv)
        end,
    }
    return fill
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
        if last.pb then UI.TipRow(tip, L.PB_LABEL, ns.FormatDuration(last.pb), C.text2, C.text) end
        ns.Routes.AddStatus(tip, last)
        if count > 0 then
            UI.TipRow(tip, L.LOCKOUTS_LABEL, ns.Lockouts.CountText(count, cooldown), C.text2, count >= CAP and C.amber or C.text)
        end
        tip:Show()
        return
    end
    if not run or not run.active then return end
    local _, lockCount, _, nextFreeIn = ns.Lockouts.GetSlots()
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
            UI.TipRow(tip, (L.TIP_RUN_AVG or "Avg (%d)"):format(run.count), ns.FormatDuration(run.avg), C.text2, C.text2)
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
    if lockCount >= 3 then
        UI.TipSpacer(tip)
        local hc = lockCount >= CAP - 1 and C.amber or C.gold
        tip:AddLine(L.TIP_PACING_HEAD, hc[1], hc[2], hc[3])
        UI.TipRow(tip, L.LOCKOUTS_LABEL, ns.Lockouts.CountText(lockCount, nextFreeIn), C.text2, C.text)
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
    tip:AddLine(L.TIP_RECEIVED, C.text3[1], C.text3[2], C.text3[3], true)

    local goalGold = tonumber(cfg.goldGoal) or 0
    if goalGold > 0 then
        local goalCopper = goalGold * 10000
        local pct = math.floor(math.max(0, math.min(100, (shownTotal / goalCopper) * 100)) + 0.5)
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
            UI.TipRow(tip, L.TIP_GOAL_REMAINING or "ETA", "~" .. ns.FormatDuration(etaSec, etaSec >= 3600), C.text2, C.text2)
        elseif stats.elapsed < 60 then
            tip:AddLine(L.TIP_GOAL_ETA_WAIT, C.text3[1], C.text3[2], C.text3[3])
        end
    end
    if not view.inCombat and ((microBox and owner == microBox.gphHit) or (compactBox and owner == compactBox.goalRow)) then
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", goalGold > 0 and L.TIP_GOAL_CLICK or L.TIP_GOAL_SET)
    end
    tip:Show()
end

local function createGoalEditBox(parent, width, height, onClose)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetSize(width, height)
    eb:SetAutoFocus(false)
    if eb.SetNumeric then eb:SetNumeric(true) end
    if eb.SetMaxLetters then eb:SetMaxLetters(6) end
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

    local function finish(commit)
        if not eb:IsShown() then return end
        local txt = eb:GetText()
        eb:Hide()
        if eb.ClearFocus then eb:ClearFocus() end
        if commit then
            ns.SetGoldGoal(txt)
        end
        if onClose then onClose() end
    end
    eb:SetScript("OnEnterPressed", function() finish(true) end)
    eb:SetScript("OnEscapePressed", function() finish(false) end)
    eb:SetScript("OnEditFocusLost", function() finish(false) end)
    return eb
end

local function openGoalEdit(eb, onOpen)
    if view.inCombat or not eb or not ns.db or not ns.db.hud then return end
    local cur = tonumber(ns.db.hud.goldGoal) or 0
    eb:SetText(cur > 0 and tostring(cur) or "")
    if onOpen then onOpen() end
    eb:Show()
    if eb.SetFocus then eb:SetFocus() end
    if eb.HighlightText then eb:HighlightText() end
end

local function closeGoalEditors()
    if compactBox and compactBox.goalEdit and compactBox.goalEdit:IsShown() then
        compactBox.goalEdit:Hide()
        if compactBox.goalEdit.ClearFocus then compactBox.goalEdit:ClearFocus() end
        compactBox.goalTxt:Show()
        compactBox.goalTargetFs:Show()
        compactBox.goalPct:Show()
    end
    if microBox and microBox.goalEdit and microBox.goalEdit:IsShown() then
        microBox.goalEdit:Hide()
        if microBox.goalEdit.ClearFocus then microBox.goalEdit:ClearFocus() end
        if ns.db and ns.db.hud and ns.db.hud.showSessionTotal then
            microBox.dotSep:Show()
            microBox.total:Show()
        end
    end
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
    if mode == "always" then return true end
    local inInst = ns.Lockouts and ns.Lockouts.GetCurrentInstance() ~= nil
    local unreset = ns.Lockouts and ns.Lockouts.HasUnresetInstance and ns.Lockouts.HasUnresetInstance() or false
    return inInst or unreset or (lockCount > 0) or (run and (run.active or run.pbFlash))
end

local function applyRunIcon(f, record, isPaused, vecSize, iconSize)
    if record and ns.Media.SetZone(f.runZoneIco, record.name, record.key) then
        f.runZoneIco:SetSize(iconSize, iconSize)
        local shade = isPaused and 0.72 or 1
        f.runZoneIco:SetVertexColor(shade, shade, shade, 1)
        f.runZoneIco:Show()
        if f.runIcoKey then f.runIcoKey:Show() end
        f.runVecIco:Hide()
        f.runIco = f.runZoneIco
        return iconSize
    end
    f.runVecIco:SetSize(vecSize, vecSize)
    ns.Media.SetIcon(f.runVecIco, "dungeon")
    local col = isPaused and C.amber or C.gold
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
    local action = not view.inCombat and ns.BagActions.GetHudAction()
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

local function measureTextW(fs, fallback)
    local w = fs and (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs.GetStringWidth and fs:GetStringWidth()) or 0
    if ns.PlainNum(w) and w > 0 then return math.ceil(w) end
    local txt = fs and fs.GetText and fs:GetText() or ""
    return math.max(fallback or 20, math.ceil(#txt * 7))
end

local RUN_SLOT_SAMPLES = {
    mmss   = { "00:00", "44:44", "88:88" },
    hhmmss = { "00:00:00", "44:44:44", "88:88:88" },
    h3mmss = { "000:00:00", "444:44:44", "888:88:88" },
    d1     = { "+0:00", "+4:44", "+8:88" },
    d2     = { "+00:00", "+44:44", "+88:88" },
    d3     = { "+0:00:00", "+4:44:44", "+8:88:88" },
    d4     = { "+00:00:00", "+44:44:44", "+88:88:88" },
}

local function clearRunSlotCache(f)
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
-- Quiet, high-craft Big-Drop Toast (20g+ default, native AnimationGroup, 0 OnUpdate)
-- ---------------------------------------------------------------------------
local showNextDrop

local function buildDropToast()
    if dropToast or type(CreateFrame) ~= "function" then return end
    local t = CreateFrame("Frame", "HIVEFarmDropToast", UIParent)
    t:SetSize(TOAST_W, 64)
    t:SetPoint("TOP", UIParent, "TOP", 0, -148)
    t:SetFrameStrata("HIGH")
    t:EnableMouse(false)
    t:Hide()

    t.keyline = UI.OuterKeyline(t, 0.85)
    t.bg = t:CreateTexture(nil, "BACKGROUND")
    t.bg:SetAllPoints(t)
    UI.SetColor(t.bg, C.night, 0.96)
    t.border = UI.Border(t, C.edge2, 0.88)

    t.iconBox = CreateFrame("Frame", nil, t)
    t.iconBox:SetSize(44, 44)
    t.iconBox:SetPoint("LEFT", 14, 0)
    t.iconBorder = UI.Border(t.iconBox, C.gold, 0.90)
    -- Separate Blizzard-icon vs addon-TRILINEAR texture objects so neither ever switches filter mode
    t.addonIcon = UI.Unsnap(t.iconBox:CreateTexture(nil, "ARTWORK"))
    t.addonIcon:SetPoint("TOPLEFT", 1, -1)
    t.addonIcon:SetPoint("BOTTOMRIGHT", -1, 1)
    t.addonIcon:SetTexCoord(0, 1, 0, 1)
    t.addonIcon:Hide()
    t.itemIcon = UI.Unsnap(t.iconBox:CreateTexture(nil, "ARTWORK"))
    t.itemIcon:SetPoint("TOPLEFT", 1, -1)
    t.itemIcon:SetPoint("BOTTOMRIGHT", -1, 1)
    t.itemIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.itemIcon:Hide()
    t.icon = t.itemIcon

    t.val = UI.Text(t, 18, C.gold, "num")
    t.val:SetPoint("RIGHT", -16, 0)

    t.name = UI.Text(t, 18, C.text, "strong")
    t.name:SetPoint("LEFT", t.iconBox, "RIGHT", 14, 0)
    t.name:SetJustifyH("LEFT")
    t.name:SetWordWrap(false)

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
            if dropStopping then return end
            dropShowing = false
            dropShownAt = 0
            t:Hide()
            showNextDrop()
        end)
        ag:SetScript("OnStop", function()
            if dropStopping then return end
            dropShowing = false
            dropShownAt = 0
            t:Hide()
            if #dropQueue > 0 and C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.5, function() showNextDrop() end)
            end
        end)
        t.anim = ag
    end

    t:SetScript("OnHide", function()
        if dropStopping or not dropShowing then return end
        dropShowing = false
        dropShownAt = 0
        dropStopping = true
        if t.anim and t.anim.Stop then
            t.anim:Stop()
        end
        if t:IsShown() then
            t:Hide()
        end
        dropStopping = false
        if #dropQueue > 0 and C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.5, function() showNextDrop() end)
        end
    end)

    dropToast = t
end

local function toastNow()
    if type(GetTime) == "function" then
        local ok, nowT = pcall(GetTime)
        if ok and ns.PlainNum(nowT) then return nowT end
    end
    return ns.Now()
end

showNextDrop = function()
    if dropShowing and dropToast then
        local hidden = dropToast.IsShown and not dropToast:IsShown()
        local stopped = dropToast.anim and dropToast.anim.IsPlaying and not dropToast.anim:IsPlaying()
        local timedOut = dropShownAt > 0 and (toastNow() - dropShownAt) >= 6
        if hidden or stopped or timedOut then
            dropShowing = false
            dropShownAt = 0
        end
    end
    if dropShowing or #dropQueue == 0 then return end
    if not dropToast then buildDropToast() end
    if not dropToast then
        dropQueue = {}
        return
    end
    local entry = table.remove(dropQueue, 1)
    local t = dropToast
    if entry.kind == "notice" then
        local ac = entry.accentColor or C.ok
        local tc = entry.titleColor or C.text
        t.border:SetColor(C.edge2, 0.88)
        local nIcon = entry.icon or (ns.Media and ns.Media.ICON) or 134400
        local isAddonTex = type(nIcon) == "string" and nIcon:find("AddOns\\HIVEFarm\\Media\\", 1, true) ~= nil
        local activeTex = isAddonTex and t.addonIcon or t.itemIcon
        local otherTex = isAddonTex and t.itemIcon or t.addonIcon
        ns.Media.SetTex(activeTex, nIcon)
        activeTex:SetVertexColor(1, 1, 1, 1)
        activeTex:Show()
        otherTex:Hide()
        t.icon = activeTex
        t.iconBorder:SetColor(ac, 0.90)
        t.name:SetText(entry.title or "")
        t.name:SetTextColor(tc[1], tc[2], tc[3], 1)
        t.val:SetText(entry.rightText or "")
        t.val:SetTextColor(ac[1], ac[2], ac[3], 1)
    else
        local qr, qg, qb = UI.QualityTextColor(entry.quality)
        local rr, rg, rb = UI.QualityColor(entry.quality)
        t.border:SetColor(C.edge2, 0.88)
        ns.Media.SetTex(t.itemIcon, entry.icon or 134400)
        t.itemIcon:SetVertexColor(1, 1, 1, 1)
        t.itemIcon:Show()
        t.addonIcon:Hide()
        t.icon = t.itemIcon
        TOAST_QCOL[1], TOAST_QCOL[2], TOAST_QCOL[3] = rr, rg, rb
        t.iconBorder:SetColor(TOAST_QCOL, 0.90)
        local qtyStr = (entry.qty and entry.qty > 1) and (" " .. entry.qty .. "×") or ""
        t.name:SetText((entry.name or "Item") .. qtyStr)
        t.name:SetTextColor(qr, qg, qb, 1)
        t.val:SetText(ns.FormatGold(entry.totalValue or 0, true))
        local vc = UI.MoneyColor(entry.totalValue or 0, true)
        t.val:SetTextColor(vc[1], vc[2], vc[3], 1)
    end

    -- Name uses all space left of the value (no early "..." cut-off)
    local vw = (t.val.GetUnboundedStringWidth and t.val:GetUnboundedStringWidth())
        or (t.val.GetStringWidth and t.val:GetStringWidth()) or 0
    if not ns.PlainNum(vw) or vw <= 0 then vw = 60 end
    t.name:SetWidth(math.max(140, TOAST_W - 14 - 44 - 14 - math.ceil(vw) - 16 - 12))

    dropShowing = true
    dropShownAt = toastNow()
    t:SetAlpha(1)
    t:Show()
    if entry.sound ~= false and type(PlaySound) == "function" then
        local sid = (type(entry.sound) == "number" and entry.sound)
            or (type(SOUNDKIT) == "table" and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 8959
        pcall(PlaySound, sid)
    end
    if t.anim then
        dropStopping = true
        t.anim:Stop()
        dropStopping = false
        t.anim:Play()
    elseif C_Timer and type(C_Timer.After) == "function" then
        local myShownAt = dropShownAt
        C_Timer.After(4.2, function()
            if dropShowing and dropShownAt == myShownAt then
                if dropToast then dropToast:Hide() end
                dropShowing = false
                dropShownAt = 0
                showNextDrop()
            end
        end)
    else
        dropShowing = false
        dropShownAt = 0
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
    if view.lastFrameless == frameless then return end
    view.lastFrameless = frameless
    local cf = compactBox
    if cf then
        UI.SetFloatingShadow(cf.sub, frameless)
        UI.SetFloatingLegibility(cf.clock, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.bagWarn, frameless, 13, "strong")
        UI.SetFloatingLegibility(cf.received, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.gph, frameless, 26, "num")
        UI.SetFloatingLegibility(cf.gphUnit, frameless, 13, "body")
        UI.SetFloatingLegibility(cf.totalVal, frameless, 16, "num")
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
        UI.SetFloatingLegibility(cf.goalTxt, frameless, 12, "num")
        UI.SetFloatingLegibility(cf.goalTargetFs, frameless, 12, "body")
        UI.SetFloatingLegibility(cf.goalPct, frameless, 12, "num")
        UI.SetFloatingLegibility(cf.runTime, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.runZone, frameless, 13, "body")
        UI.SetFloatingLegibility(cf.runPb, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.runDelta, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.runMeasure, frameless, 13, "num")
        clearRunSlotCache(cf)
        UI.SetFloatingLegibility(cf.lockCountFs, frameless, 13, "num")
        UI.SetFloatingLegibility(cf.lockMeta, frameless, 12, "body")
        UI.SetFloatingLegibility(cf.lootTitle, frameless, 12, "strong")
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
            cf.lootSortBtn.tint = c
            cf.lootSortBtn.ico:SetVertexColor(c[1], c[2], c[3], 1)
        end
        if cf.lootExpandBtn and cf.lootExpandBtn.lbl then
            UI.SetFloatingLegibility(cf.lootExpandBtn.lbl, frameless, 12, "strong")
        end
    end
    local mf = microBox
    if mf then
        UI.SetFloatingLegibility(mf.gph, frameless, 15, "num")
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
        clearRunSlotCache(mf)
        UI.SetFloatingLegibility(mf.bagFs, frameless, 12, "strong")
        UI.SetFloatingLegibility(mf.lockTxt, frameless, 12, "num")
    end
end

local function updatePips(pips, count, frameless)
    if pips._lastCount == count and pips._lastFl == frameless then return end
    pips._lastCount, pips._lastFl = count, frameless
    local isFull = count >= CAP
    local isWarn = not isFull and count >= CAP - 1
    for i = 1, CAP do
        local p = pips[i]
        if i <= count then
            UI.SetColor(p, isFull and C.ember or (isWarn and C.amber or C.gold), 1)
            if p._bg then UI.SetColor(p._bg, C.void, 0) end
            if p._bd then p._bd:SetColor(C.edge, 0) end
        else
            UI.SetColor(p, C.void, 0)
            if p._bg then UI.SetColor(p._bg, C.void, frameless and 0 or 0.90) end
            if p._bd then
                p._bd:SetColor(frameless and C.text2 or C.edge, frameless and 0.65 or (p._bdAlpha or 0.55))
            end
        end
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
        btn:SetIcon(ok and "reset" or "lock")
        if ok then
            btn:SetPalette(C.stone2, frameless and 0 or 0.88, C.edge2, C.text3, C.text, C.white, frameless and 0 or 0.90)
        end
        btn:SetFrameless(frameless)
    else
        local icoName = ok and "reset" or "lock"
        btn:SetAction(icoName, L.RESET_BTN)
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
            title = L.NOTICE_GOLD_GOAL or "Gold goal reached",
            rightText = ns.FormatGoal(goalGold),
            accentColor = C.ok,
            titleColor = C.gold,
            icon = ns.Media and ns.Media.ICON or nil,
        })
    end
end

local function getHudAction(cfg)
    if view.inCombat then return nil end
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
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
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
        -- Armed, the next click deletes: as red as New when it asks.
        if btn._confirmJunk then
            btn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            btn:SetPalette(C.stone2, C.stone3, C.edge, C.text3, C.text, C.text2, 0.80, 0.90)
        end
        btn:SetFrameless(frameless and not btn._confirmJunk)
        local label, value, color = L.HUD_DROP_JUNK_NAME, ns.FormatGold(val, true), UI.MoneyColorNum(val, false)
        if btn._confirmJunk then
            label = (item.stackCount or 1) .. "× " .. (item.name or item.link)
            value, color = L.JUNK_CONFIRM, C.white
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
                L.DE_BTN_NAME or "Disenchant", gainStr, UI.MoneyColorNum(hudAct.gain or 0, true), frameless, countStr)
        end
    elseif hudAct and (hudAct.kind == "open" or hudAct.kind == "combine") then
        f.junkBtn:Hide()
        if deBtn then
            if hudAct.spec then hudAct.spec.frameless = frameless and true or false end
            ns.Disenchant.SyncSecureMacro(deBtn, f.deSlot, true, "MEDIUM", hudAct.spec)
        end
    else
        f.junkBtn:Hide()
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
    end
end

-- Tooltips always work. While clicks pass through, a frame only notices the mouse and leaves every button to the game.
local function hoverMouse(frame, clicks)
    frame:SetMouseMotionEnabled(true)
    frame:SetMouseClickEnabled(clicks)
end

function HUD.ApplyCombatMouse()
    if not root or not ns.db then return end
    local pass = view.inCombat and ns.db.hud.clickThroughCombat
    if view.lastMousePass == pass then return end
    view.lastMousePass = pass
    local on = not pass
    -- The small buttons and the wheel over the list stay usable mid-fight (pure non-secure Lua frames, zero combat
    -- taint). The surface between them passes clicks on, so turning the camera or picking a target never gets stuck.
    root:EnableMouse(on)
    if compactBox then
        for _, frame in ipairs({ compactBox.gphBlock, compactBox.runBlock, compactBox.lockTipHit, compactBox.goalRow,
            compactBox.junkBtn, compactBox.resetBtn }) do hoverMouse(frame, on) end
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
    if not built or not root:IsShown() or view.inCombat then return end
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
    local other = f == compactBox and microBox or compactBox
    if other.junkBtn and other.junkBtn:IsShown() then other.junkBtn:Hide() end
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
    if confirmSession and (confirmSession ~= ns.db.session or cfg.mode == "micro" or view.confirmResetUntil == 0) then
        return false
    end
    if (now < view.confirmResetUntil) ~= hudCache.confirming then return false end
    local activeBox = (cfg.mode == "micro") and microBox or compactBox
    if activeBox and activeBox.junkBtn and activeBox.junkBtn._confirmJunk
        and not view.inCombat and now >= (activeBox.junkBtn._junkUntil or 0) then
        return false
    end
    if hudCache.combineCooling
        or (ns.BagActions and ns.BagActions.HasCombineCooldown and ns.BagActions.HasCombineCooldown()) then
        local combineSig = ns.BagActions and ns.BagActions.GetCombineTickSig and ns.BagActions.GetCombineTickSig() or ""
        if combineSig ~= hudCache.combineSig then
            if hudCache.combineCooling and combineSig:sub(1, 9) == "cooldown:" and not view.inCombat then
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
            hudCache.microUnitW = measureTextW(microBox.gphUnit, 14)
        else
            compactBox.gphUnit:SetText(unit)
            compactBox._unitStr = unit
            compactBox.totalVal:SetShown(cfg.showSessionTotal)
        end
        hudCache.shownGph, hudCache.gphKey = nil, nil
    end
    if cfg.mode == "micro" then
        if elapsed < 60 and elapsed ~= hudCache.elapsed then
            hudCache.elapsed = elapsed
            microBox.gph:SetText(UI.TickDuration(elapsed, false))
        end
        hudCache.elapsed = elapsed
        if shownGph ~= hudCache.shownGph then
            hudCache.shownGph = shownGph
            local gphKey = UI.GphDisplayKey(shownGph)
            if gphKey ~= hudCache.gphKey then
                local gphStr = UI.TickGPH(shownGph, gphKey)
                microBox.gph:SetText(gphStr)
                local isLiveOrData = running or hasData
                local gc = (isLiveOrData and shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
                if gc ~= hudCache.gphCol then
                    hudCache.gphCol = gc
                    microBox.gph:SetTextColor(gc[1], gc[2], gc[3], 1)
                end
                local gphW = measureTextW(microBox.gph, 24) + 1 + (hudCache.microUnitW or 14)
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
                    microBox.gphHit:SetWidth(gphW + totSlotW + 6)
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
        if hudCache.showInst and lockCount >= CAP and nextFreeIn then
            local seconds = math.floor(nextFreeIn + 0.5)
            if seconds ~= hudCache.lockNextSec then
                hudCache.lockNextSec = seconds
                microBox.lockTxt:SetText(ns.Lockouts.StartText(lockCount, seconds, true))
            end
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
                local isLiveOrData = running or hasData
                local gc = (isLiveOrData and shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
                if gc ~= compactBox._gphCol then
                    compactBox._gphCol = gc
                    hudCache.gphCol = gc
                    compactBox.gph:SetTextColor(gc[1], gc[2], gc[3], 1)
                end
            end
            if (cfg.goldGoal or 0) > 0 then
                local minutes = ns.GoalMinutes(useNet and net or gross, shownGph)
                if minutes ~= hudCache.goalMinutes then
                    hudCache.goalMinutes = minutes
                    compactBox.goalPct:SetText(goalProgress(hudCache.goalPct, minutes))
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
        if hudCache.showInst then
            local nextSec = (lockCount >= CAP and ns.PlainNum(nextFreeIn)) and math.floor(nextFreeIn + 0.5) or nil
            if nextSec ~= hudCache.lockNextSec then
                hudCache.lockNextSec = nextSec
                compactBox.lockMeta:SetText(ns.Lockouts.StartText(lockCount, nextFreeIn))
            end
            if cfg.showResetBtn then
                local canR = ns.Lockouts.CanReset(false, lockCount, nextFreeIn, knownInside)
                if canR ~= hudCache.canReset then
                    hudCache.canReset = styleResetButton(compactBox.resetBtn, false, fl, lockCount, nextFreeIn, knownInside)
                end
            end
        end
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

function HUD.Refresh(clockOnly, now, knownInside)
    if not built or not ns.db then return end
    local t = now or ns.Now()
    if view.confirmResetUntil > 0 and t >= view.confirmResetUntil then view.confirmResetUntil = 0 end
    if clockOnly and tickHUD(t, knownInside) then return end
    local cfg = ns.db.hud
    if confirmSession and (confirmSession ~= ns.db.session or not cfg.shown or cfg.mode == "micro" or view.confirmResetUntil == 0) then
        confirmSession, view.confirmResetUntil = nil, 0
    end
    local stats = ns.Tracker.FillStats and ns.Tracker.FillStats(statsBuf, t) or ns.Tracker.GetStats(t)
    checkGoldGoalAlert(stats)
    root:SetShown(cfg.shown and true or false)
    if not cfg.shown then
        hudCache.valid, hudCache.shown = false, false
        ns.LootTip.Hide()
        if deBtn then ns.Disenchant.HideSecureOverlay(deBtn) end
        return
    end

    local scale = cfg.scale or 1.0
    if root._lastScale ~= scale then
        root._lastScale = scale
        root:SetScale(scale)
    end
    local effScale = (root.GetEffectiveScale and root:GetEffectiveScale()) or scale
    local floating = cfg.frameless and true or false
    if effScale ~= lastEffScale or floating ~= view.lastFrameless then
        lastEffScale = effScale
        ns.Media.SetHeader(root, compactBox.icon, compactBox.title, "compact")
        ns.Media.SetHeader(root, microBox.icon, nil, "micro")
        clearRunSlotCache(compactBox)
        clearRunSlotCache(microBox)
        applyFloatingLegibility(floating)
    end
    HUD.ApplyCombatMouse()

    local run = ns.Tracker.FillRunState and ns.Tracker.FillRunState(runBuf, t) or ns.Tracker.GetRunState(t)
    local lockSlots, lockCount, _, nextFreeIn, denied = ns.Lockouts.GetSlots(t)

    local isMicro = (cfg.mode == "micro")
    microBox:SetShown(isMicro)
    compactBox:SetShown(not isMicro)
    if isMicro or not cfg.showLootTicker then ns.LootTip.Hide() end

    if isMicro then
        view.layoutMicro(microBox, stats, run, lockCount, nextFreeIn, t)
    else
        view.layoutCompact(compactBox, stats, run, lockCount, nextFreeIn, t)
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
    hudCache.lockNextSec = (lockCount >= CAP and ns.PlainNum(nextFreeIn)) and math.floor(nextFreeIn + 0.5) or nil
    hudCache.denied = denied
    hudCache.unreset = ns.Lockouts.HasUnresetInstance(t)
    hudCache.runActive = run.active
    hudCache.runPaused = run.paused and true or false
    hudCache.runKey = run.key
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

    compactBox = view.buildCompact(root)
    microBox = view.buildMicro(root)
    deBtn = ns.Disenchant.CreateSecureButton("HIVEFarmHUDDisenchantBtn", TILE_W - 20, 26)
    buildDropToast()
    built = true
    view.compact = compactBox

    HUD.Refresh()
end

ns.On("LOGIN_UI", function()
    view.inCombat = type(InCombatLockdown) == "function" and InCombatLockdown() or false
    build()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        view.inCombat = true
        closeGoalEditors()
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        view.inCombat = false
        if not deBtn then deBtn = ns.Disenchant.CreateSecureButton("HIVEFarmHUDDisenchantBtn", TILE_W - 20, 26) end
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
end)

ns.On("FONTS_CHANGED", function()
    if not built then return end
    for i = 1, #compactBox.lootRows do compactBox.lootRows[i]._cQty = nil end
    compactBox._lootRest = nil
    clearRunSlotCache(compactBox)
    clearRunSlotCache(microBox)
    HUD.Refresh()
end)
ns.On("TRACKER_UPDATED", function() HUD.Refresh() end)
ns.On("LOCKOUTS_CHANGED", function() HUD.Refresh() end)
ns.On("DISENCHANT_UPDATED", function() HUD.Refresh() end)
ns.On("BAG_ACTIONS_UPDATED", function() HUD.Refresh() end)
ns.On("HUD_CHANGED", function() HUD.Refresh() end)
ns.On("BIG_DROP", function(drop) HUD.ShowDropAlert(drop) end)
ns.On("LOCKOUT_SLOT_FREED", function(count, cap)
    local L = ns.L or {}
    HUD.ShowNoticeToast({
        title = L.NOTICE_SLOT_FREED or "Estimated count",
        rightText = ("%d/%d"):format(count or 0, cap or CAP),
        accentColor = C.amber,
        titleColor = C.gold,
        icon = ns.Media and ns.Media.ICON or nil,
    })
end)

-- Shared drawing, input and tooltip helpers.
view.CAP = CAP
view.FRAMELESS_META_COL = FRAMELESS_META_COL
view.MICRO_BASE_W = MICRO_BASE_W
view.MICRO_MAX_W = MICRO_MAX_W
view.PLAY_HOVER_OK = PLAY_HOVER_OK
view.TILE_W = TILE_W
view.applyRunIcon = applyRunIcon
view.clearJunk = clearJunk
view.clickJunk = clickJunk
view.createGoalEditBox = createGoalEditBox
view.getHudAction = getHudAction
view.goalProgress = goalProgress
view.handleNewSessionClick = handleNewSessionClick
view.hideTip = hideTip
view.hudCache = hudCache
view.makePipTrack = makePipTrack
view.measureTextW = measureTextW
view.openGoalEdit = openGoalEdit
view.resetTooltip = resetTooltip
view.runDeltaClass = runDeltaClass
view.runDeltaSlotW = runDeltaSlotW
view.runTimeClass = runTimeClass
view.runTimeSlotW = runTimeSlotW
view.shouldShowInstances = shouldShowInstances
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
