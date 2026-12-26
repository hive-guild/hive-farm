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
local built = false
local inCombat = false
local confirmResetUntil, confirmSession = 0, nil
local lastMousePass
local lastFrameless = nil
local lastEffScale = nil
local lootExpanded = false
local lootOffset = 0
local lootHeld, lootSeen = false, 0 -- keep a scrolled list in place, and the last drop it has drawn
local lootLastRow = nil -- the last visible row, which a drop from further down can borrow
local lootWheel = false -- drawing for the mouse wheel: rows move under the mouse on purpose
local LOOT_MAX_EXPANDED = 8
local NO_ITEMS = {}
local FRESH_SECONDS = 5
local freshDrops, freshTimer = {}, false -- entry -> { qty, untilAt }: what just dropped, lit up for a moment
local dropQueue = {}
local dropShowing = false
local dropShownAt = 0
local dropStopping = false
local PLAY_HOVER_OK = { 0.11, 0.27, 0.18 }
local FRAMELESS_META_COL = { 0.82, 0.86, 0.92 }
local MICRO_DOT_COL = { 0.361, 0.408, 0.478 }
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
    local confirming = ns.Now() < confirmResetUntil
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
    if not inCombat and ((microBox and owner == microBox.gphHit) or (compactBox and owner == compactBox.goalRow)) then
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
    if inCombat or not eb or not ns.db or not ns.db.hud then return end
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
    if not st.hasData and now >= confirmResetUntil then return end
    if st.hasData and now >= confirmResetUntil then
        confirmResetUntil, confirmSession = now + 4, ns.db.session
        HUD.Refresh()
        if btn and _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(btn) then
            showNewSessionTooltip(btn)
        end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(4.1, function()
                if confirmResetUntil > 0 and ns.Now() >= confirmResetUntil then
                    confirmResetUntil = 0
                    if ns.db and ns.db.hud and ns.db.hud.shown then HUD.Refresh() end
                end
            end)
        end
        return
    end
    confirmResetUntil = 0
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

-- One row per item: the most valuable first, or the newest.
local function lootItems()
    if ns.db.hud.lootSort == "latest" then return ns.Tracker.GetLatestItems() end
    return ns.Tracker.GetSortedItems()
end

local function lootListShown()
    local cfg = ns.db and ns.db.hud
    return built and cfg and cfg.shown and cfg.mode ~= "micro" and cfg.showLootTicker and true or false
end

local function rowHovered(row)
    return row ~= nil and row:IsShown() and row:IsMouseOver()
end

-- While the mouse holds the last row, a fresh drop further down can't light up there. It waits until the mouse leaves.
local function keepWaitingDrops(now)
    local f, n = compactBox, 0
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
    local action = not inCombat and ns.BagActions.GetHudAction()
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
        confirmResetUntil = 0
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
        r:SetMouseClickEnabled(not lastMousePass)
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
        if lastFrameless then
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
    if lastFrameless then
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
    sortBtn.tint = lastFrameless and FRAMELESS_META_COL or C.text3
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
    if lastFrameless then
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

local function buildMicro(parent)
    local L = ns.L
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(MICRO_BASE_W, 34)
    f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.sheen = UI.AddSheen(f, 20)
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
    if f.gphHit.RegisterForClicks then f.gphHit:RegisterForClicks("LeftButtonUp") end
    f.gphHit:RegisterForDrag("LeftButton")
    f.gphHit:SetScript("OnDragStart", startRootDrag)
    f.gphHit:SetScript("OnDragStop", stopRootDrag)
    f.gphHit:SetScript("OnEnter", showGphTooltip)
    f.gphHit:SetScript("OnLeave", hideTip)

    f.gph = UI.Text(f.row1, 14, C.gold, "num")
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

    f.goalEdit = createGoalEditBox(f.row1, 66, 18, function()
        if ns.db and ns.db.hud and ns.db.hud.showSessionTotal then
            f.dotSep:Show()
            f.total:Show()
        end
        HUD.Refresh()
    end)
    f.goalEdit:SetPoint("LEFT", f.gphUnit, "RIGHT", 6, 0)
    if f.goalEdit.SetFrameLevel and f.gphHit.GetFrameLevel then
        f.goalEdit:SetFrameLevel((f.gphHit:GetFrameLevel() or 1) + 5)
    end
    f.gphHit:SetScript("OnClick", function()
        if inCombat then return end
        hideTip()
        openGoalEdit(f.goalEdit, function()
            f.dotSep:Hide()
            f.total:Hide()
        end)
        HUD.Refresh()
    end)

    -- 3 borderless ghost controls anchored cleanly to right edge
    f.closeBtn = UI.IconButton(f.row1, 20, "close", C.text3, C.emberRim, function()
        HUD.SetShown(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", f.row1, "RIGHT", -6, 0)
    wireTip(f.closeBtn, ns.TITLE, L.TIP_HIDE_HUD)

    f.winBtn = UI.IconButton(f.row1, 20, "gear", C.text2, C.white, function()
        if ns.Window then ns.Window.Toggle() end
    end, true)
    f.winBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -2, 0)
    wireTip(f.winBtn, ns.TITLE, L.TIP_OPEN_WINDOW)

    f.swapBtn = UI.IconButton(f.row1, 20, "expand", C.text2, C.white, function()
        HUD.SwapMode()
    end, true)
    f.swapBtn:SetPoint("RIGHT", f.winBtn, "LEFT", -2, 0)
    wireTip(f.swapBtn, L.MODE_COMPACT, L.TIP_SWAP_TO_COMPACT)

    f.sepEnd = UI.VRule(f.row1, 14)
    UI.SetColor(f.sepEnd, C.edge2, 0.72)
    f.sepEnd:SetPoint("RIGHT", f.swapBtn, "LEFT", -5, 0)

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

    f.runHit = CreateFrame("Frame", nil, f.row2)
    f.runHit:SetPoint("LEFT", f.row2, "LEFT", 6, 0)
    f.runHit:SetSize(74, 22)
    f.runHit:EnableMouse(true)
    f.runHit:RegisterForDrag("LeftButton")
    f.runHit:SetScript("OnDragStart", startRootDrag)
    f.runHit:SetScript("OnDragStop", stopRootDrag)
    f.runHit:SetScript("OnEnter", showRunTooltip)
    f.runHit:SetScript("OnLeave", hideTip)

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
    f.pips = {}
    for i = 1, CAP do
        f.pips[i] = makePipTrack(f.pipBox, 9, 6, 0.50, "LEFT", f.pipBox, "LEFT", (i - 1) * 11, 0)
    end
    f.lockTxt = UI.Text(f.pipBox, 12, C.text2, "num")
    f.lockTxt:SetPoint("LEFT", CAP * 11 + 4, 0)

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
    f.goalTrack:Hide()

    -- Shared 24px context bag-action slot (Drop Junk > Disenchant > Open Container)
    f.deSlot = CreateFrame("Frame", nil, f)
    f.deSlot:SetSize(MICRO_BASE_W - 12, 24)
    f.deSlot:Hide()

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
    if lastFrameless == frameless then return end
    lastFrameless = frameless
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
    if inCombat then return nil end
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
        local changedAction = btn:SetItemAction(junkIco, btn._confirmJunk and L.JUNK_CONFIRM or L.HUD_DROP_JUNK_NAME,
            ns.FormatGold(val, true), UI.MoneyColorNum(val, false))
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

local function setSplitValue(fs, copper, whole, idleCol)
    fs:SetText(UI.PartText(copper, whole))
    local c = copper ~= 0 and UI.MoneyColorNum(copper, false) or idleCol
    fs:SetTextColor(c[1], c[2], c[3], 1)
end

-- ---------------------------------------------------------------------------
-- Layout routines (100% non-secure frames -> safe in combat too)
-- ---------------------------------------------------------------------------
local function layoutCompact(stats, run, lockCount, nextFreeIn, now)
    local cfg = ns.db.hud
    local L = ns.L
    local f = compactBox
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
    styleCompactButtons(f, stats, now < confirmResetUntil, fl)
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

    local prevW = root._lastW or (root.GetWidth and root:GetWidth()) or 0
    local prevH = root._lastH or (root.GetHeight and root:GetHeight()) or 0
    local newH = y + 4
    if f._lastH ~= newH then
        f._lastH = newH
        f:SetHeight(newH)
    end
    if prevW ~= TILE_W or prevH ~= newH then
        root._lastW, root._lastH = TILE_W, newH
        root:SetSize(TILE_W, newH)
    end
    if microBox and microBox.junkBtn and microBox.junkBtn:IsShown() then microBox.junkBtn:Hide() end
    syncHudActionButton(f, hudAct, fl)
    if showAction and (prevW ~= TILE_W or prevH ~= newH)
        and C_Timer and type(C_Timer.After) == "function" and not root._overlayResyncPending then
        root._overlayResyncPending = true
        C_Timer.After(0, function()
            root._overlayResyncPending = false
            if built and root:IsShown() and not inCombat and ns.db and ns.db.hud and ns.db.hud.mode ~= "micro" then
                syncHudActionButton(compactBox, getHudAction(ns.db.hud), ns.db.hud.frameless and true or false)
            end
        end)
    end
end

local function layoutMicro(stats, run, lockCount, nextFreeIn, now)
    local cfg = ns.db.hud
    local L = ns.L
    local f = microBox
    local fl = cfg.frameless and true or false
    local alpha = fl and 0 or (cfg.bgAlpha or 0.90)
    local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
    local shownGph = useNet and stats.netGph or stats.gph
    local shownTotal = useNet and stats.net or stats.gross
    local isLiveOrData = stats.running or stats.hasData
    local metaCol = fl and FRAMELESS_META_COL or C.text3

    if f._cFl ~= fl or f._cAlpha ~= alpha then
        f._cFl, f._cAlpha = fl, alpha
        UI.SetColor(f.bg, C.night, alpha)
        f.keyline:SetShown(not fl and alpha >= 0.25)
        f.sheen:SetShown(not fl and alpha >= 0.4)
        f.border:SetShown(not fl)
        f.sep1:SetShown(not fl)
        f.sepEnd:SetShown(not fl)
    end

    if stats.running then
        f.playBtn:SetIcon("pause")
        f.playBtn:SetPalette(C.stone2, fl and 0 or 0.85, C.edge2, C.gold, C.gold, C.white, fl and 0 or 0.60)
    else
        f.playBtn:SetIcon("play")
        f.playBtn:SetPalette(C.okBg, fl and 0 or 0.95, C.ok, C.okText, C.okText, C.white, fl and 0 or 0.72)
    end
    f.playBtn:SetFrameless(fl)

    local gphKey = UI.GphDisplayKey(shownGph)
    local gphStr = stats.elapsed < 60 and UI.TickDuration(stats.elapsed, false) or UI.TickGPH(shownGph, gphKey)
    f.gph:SetText(gphStr)
    f.gphUnit:SetText(stats.elapsed < 60 and "" or L.GPH_UNIT_SHORT .. (stats.ahEstCopper > 0 and "*" or ""))
    local gphCol
    if isLiveOrData then
        gphCol = shownGph ~= 0 and UI.MoneyColorNum(shownGph, true) or (fl and C.text2 or C.textDim)
        f.gph:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        f.gphUnit:SetTextColor(metaCol[1], metaCol[2], metaCol[3], 1)
    else
        gphCol = fl and C.text2 or C.textDim
        f.gph:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        f.gphUnit:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
    end
    hudCache.shownGph, hudCache.gphKey, hudCache.gphStr, hudCache.gphCol = shownGph, gphKey, gphStr, gphCol
    local unitW = measureTextW(f.gphUnit, 14)
    local gphW = measureTextW(f.gph, 24) + 1 + unitW

    local editingTotal = f.goalEdit and f.goalEdit:IsShown()
    local showTot = cfg.showSessionTotal and not editingTotal
    f.dotSep:SetShown(showTot)
    local microDotCol = fl and C.text2 or MICRO_DOT_COL
    f.dotSep:SetTextColor(microDotCol[1], microDotCol[2], microDotCol[3], 1)
    f.total:SetShown(showTot)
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
    local lowBags = type(stats.freeBagSlots) == "number" and stats.freeBagSlots <= 6
    local showInst = shouldShowInstances(lockCount, run)
    local showReset = showInst and cfg.showResetBtn
    local showRow2 = showRun or lowBags or showInst
    hudCache.showRun, hudCache.recap, hudCache.showInst, hudCache.canReset = showRun, last, showInst, nil
    hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = nil, nil, nil

    f.row1:SetHeight(showRow2 and 28 or 30)
    f.row2:SetShown(showRow2)

    local row2MinW = 0
    local row2LeftW = 0
    if showRow2 then
        f.rowRule:SetShown(not fl)

        if not showRun then
            f.runZoneIco:Hide()
            f.runVecIco:Hide()
            if f.runIcoKey then f.runIcoKey:Hide() end
        end
        f.runFs:SetShown(showRun)
        f.runHit:SetShown(showRun)
        local leftW = 8
        local runSlotW = 0
        if showRun then
            local icoW = applyRunIcon(f, last or run, run.paused, 12, 16)
            f.runFs:ClearAllPoints()
            f.runFs:SetPoint("LEFT", f.runIco, "RIGHT", 5, 0)
            f.runFs:SetText(last and ns.RunReview.Amount(last) or UI.TickDuration(run.elapsed, false))
            local rc = last and UI.MoneyColor(last.copper, true) or (run.paused and C.amber or C.text)
            f.runFs:SetTextColor(rc[1], rc[2], rc[3], 1)
            runSlotW = measureTextW(f.runFs, 40)
            if not last then
                runSlotW = runTimeSlotW(f, run.elapsed, runSlotW)
                hudCache.runElapsed, hudCache.runTimeSlotW, hudCache.runTimeClass = run.elapsed, runSlotW, runTimeClass(run.elapsed)
            end
            f.runHit:SetWidth(icoW + 5 + runSlotW + 6)
            leftW = leftW + icoW + 5 + runSlotW
        end

        f.bagIco:SetShown(lowBags)
        f.bagFs:SetShown(lowBags)
        f.bagHit:SetShown(lowBags)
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

        f.resetBtn:SetShown(showReset)
        if showReset then
            hudCache.canReset = styleResetButton(f.resetBtn, true, fl, lockCount, nextFreeIn)
        end

        f.pipBox:SetShown(showInst)
        local rightW = 8
        if showInst then
            updatePips(f.pips, lockCount, fl)
            f.lockTxt:SetText(ns.Lockouts.StartText(lockCount, nextFreeIn, true))
            local lc = lockCount >= CAP and C.emberRim or (lockCount == CAP - 1 and C.amber or C.text2)
            f.lockTxt:SetTextColor(lc[1], lc[2], lc[3], 1)
            local pipW = math.max(80, CAP * 11 + 4 + measureTextW(f.lockTxt, 22))
            f.pipBox:SetWidth(pipW)
            f.pipBox:ClearAllPoints()
            if showReset then
                f.pipBox:SetPoint("RIGHT", f.resetBtn, "LEFT", -6, 0)
                rightW = 6 + 20 + 6 + pipW
            else
                f.pipBox:SetPoint("RIGHT", f.row2, "RIGHT", -8, 0)
                rightW = 8 + pipW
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
    if showTot then
        local availTotW = math.max(24, w - (66 + gphW + 14 + 10 + 76))
        if (totW - 14) > availTotW then
            totClamped = true
            -- A partial goal like "13,707g/2…" is misleading. Keep the amount
            -- and progress line here, with the full target in the tooltip.
            if goalGold > 0 then
                f.total:SetText(totalText(shownTotal, stats))
                if measureTextW(f.total, 20) > availTotW then
                    f.total:SetText(("%d%%"):format(math.max(0, math.min(100, math.floor(shownTotal / (goalGold * 100) + 0.5)))))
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
    f.goalTrack:SetShown(showGoalBar)
    if showGoalBar then
        local ratio = math.max(0, math.min(1, shownTotal / (goalGold * 10000)))
        local reached = shownTotal >= goalGold * 10000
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
        local fillW = math.floor(trackW * ratio + 0.5)
        if fillW > 0 then
            f.goalFill:SetWidth(fillW)
            UI.SetColor(f.goalFill, reached and C.ok or C.gold, 0.95)
            f.goalFill:Show()
        else
            f.goalFill:Hide()
        end
    end
    local h = baseH

    f.deSlot:SetShown(showAction)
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

    local prevW = root._lastW or (root.GetWidth and root:GetWidth()) or 0
    local prevH = root._lastH or (root.GetHeight and root:GetHeight()) or 0
    if f._lastW ~= w or f._lastH ~= h then
        f._lastW, f._lastH = w, h
        f:SetSize(w, h)
    end
    if prevW ~= w or prevH ~= h then
        root._lastW, root._lastH = w, h
        root:SetSize(w, h)
    end
    if compactBox and compactBox.junkBtn and compactBox.junkBtn:IsShown() then compactBox.junkBtn:Hide() end
    syncHudActionButton(f, hudAct, fl)
    if showAction and (prevW ~= w or prevH ~= h)
        and C_Timer and type(C_Timer.After) == "function" and not root._overlayResyncPending then
        root._overlayResyncPending = true
        C_Timer.After(0, function()
            root._overlayResyncPending = false
            if built and root:IsShown() and not inCombat and ns.db and ns.db.hud and ns.db.hud.mode == "micro" then
                syncHudActionButton(microBox, getHudAction(ns.db.hud), ns.db.hud.frameless and true or false)
            end
        end)
    end
end

-- Tooltips always work. While clicks pass through, a frame only notices the mouse and leaves every button to the game.
local function hoverMouse(frame, clicks)
    frame:SetMouseMotionEnabled(true)
    frame:SetMouseClickEnabled(clicks)
end

function HUD.ApplyCombatMouse()
    if not root or not ns.db then return end
    local pass = inCombat and ns.db.hud.clickThroughCombat
    if lastMousePass == pass then return end
    lastMousePass = pass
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
    if confirmSession and (confirmSession ~= ns.db.session or cfg.mode == "micro" or confirmResetUntil == 0) then
        return false
    end
    if (now < confirmResetUntil) ~= hudCache.confirming then return false end
    local activeBox = (cfg.mode == "micro") and microBox or compactBox
    if activeBox and activeBox.junkBtn and activeBox.junkBtn._confirmJunk
        and not inCombat and now >= (activeBox.junkBtn._junkUntil or 0) then
        return false
    end
    if hudCache.combineCooling
        or (ns.BagActions and ns.BagActions.HasCombineCooldown and ns.BagActions.HasCombineCooldown()) then
        local combineSig = ns.BagActions and ns.BagActions.GetCombineTickSig and ns.BagActions.GetCombineTickSig() or ""
        if combineSig ~= hudCache.combineSig then
            if hudCache.combineCooling and combineSig:sub(1, 9) == "cooldown:" and not inCombat then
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

function HUD.Refresh(clockOnly, now, knownInside)
    if not built or not ns.db then return end
    local t = now or ns.Now()
    if clockOnly and tickHUD(t, knownInside) then return end
    local cfg = ns.db.hud
    if confirmSession and (confirmSession ~= ns.db.session or not cfg.shown or cfg.mode == "micro" or confirmResetUntil == 0) then
        confirmSession, confirmResetUntil = nil, 0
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
    if effScale ~= lastEffScale or floating ~= lastFrameless then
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
        layoutMicro(stats, run, lockCount, nextFreeIn, t)
    else
        layoutCompact(stats, run, lockCount, nextFreeIn, t)
    end
    hudCache.valid = true
    hudCache.shown = true
    hudCache.mode = cfg.mode
    hudCache.frameless = floating
    hudCache.scale = scale
    hudCache.confirming = t < confirmResetUntil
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
            local hasRun = (type(db.run) == "table" and db.run.resumedAt ~= nil)
            local hasLocks = db.entryDeniedUntil or (type(locks) == "table" and #locks > 0)
            local hasPB = (ns.Tracker and ns.Tracker.HasPBFlash and ns.Tracker.HasPBFlash()) or false
            local hasConfirm = (confirmResetUntil > 0)
            local hasCombineCD = (db.hud and db.hud.shown) and (
                hudCache.combineCooling
                or (ns.BagActions and ns.BagActions.HasCombineCooldown and ns.BagActions.HasCombineCooldown())
            ) or false
            if not (running or hasRun or hasLocks or hasPB or hasConfirm or hasCombineCD) then
                if ns.Lockouts.NeedsZoneCheck() then ns.Lockouts.ReconcileZone() end
                return
            end
            local now = ns.Now()
            -- Share this tick's location between auto-pause and the
            -- portal check. A reset click still queries WoW directly.
            local inFarm, rawInside = ns.Lockouts.InFarmInstance()
            local idleChanged = false
            if running and db.hud and db.hud.autoPauseIdle and ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                idleChanged = ns.Tracker.CheckIdleAutoPause(inFarm, now) == true
            end
            local reconciled = ns.Lockouts.ReconcileZone(inFarm)
            if hasConfirm and now >= confirmResetUntil then
                confirmResetUntil = 0
            end
            if not reconciled and not idleChanged then
                if db.hud.shown then HUD.Refresh(true, now, rawInside)
                elseif hasLocks then ns.Lockouts.Prune(now) end
                if ns.Window then ns.Window.Refresh(true, now, rawInside) end
                if running and ns.MinimapButton then ns.MinimapButton.RefreshBroker(now) end
            end
        end)
    end

    HUD.Refresh()
end

ns.On("LOGIN_UI", function()
    inCombat = type(InCombatLockdown) == "function" and InCombatLockdown() or false
    build()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        inCombat = true
        closeGoalEditors()
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        inCombat = false
        if not deBtn then deBtn = ns.Disenchant.CreateSecureButton("HIVEFarmHUDDisenchantBtn", TILE_W - 20, 26) end
        HUD.ApplyCombatMouse()
        HUD.Refresh()
    end)
end)

ns.On("LOOT_ADDED", markFresh)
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
ns.On("PRICES_UPDATED", function() HUD.Refresh() end)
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
