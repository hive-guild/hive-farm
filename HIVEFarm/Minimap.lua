-- Minimap.lua: HIVE-unified minimap button (matches HIVE Guild Tools & HIVE Combat).
-- Standalone: smooth dark obsidian circle + subtle ring; in button collectors (EllesmereUI/MBB):
-- plate & ring hide cleanly so the HIVE Farm icon fits flush inside the dock without clashing borders.
-- Also feeds data bars (Titan Panel, XIV Databar, ChocolateBar, EllesmereUI, ...) with the same tooltip and clicks.
local _, ns = ...

local M = {}
ns.MinimapButton = M

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5
local button
local selfPlaced, wasReparented = false, false

local SHAPES_ROUND = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

-- True when a button collector (EllesmereUI, MBB, MinimapButtonButton, ...) has adopted our button.
local function ownedByCollector()
    local map = _G.Minimap
    if not (button and map) then return false end
    if button.GetParent and button:GetParent() ~= map then
        wasReparented = true
        return true
    end
    local w = button.GetWidth and button:GetWidth() or 36
    local h = button.GetHeight and button:GetHeight() or 36
    if ns.PlainNum(w) and ns.PlainNum(h) and w > 0 and h > 0 and math.min(w, h) < 30 then
        return true
    end
    if wasReparented then return false end
    if selfPlaced and button.GetPoint then
        local ok, pt, relTo = pcall(button.GetPoint, button, 1)
        if ok and pt ~= nil and (relTo ~= map or pt ~= "CENTER") then
            return true
        end
    end
    return false
end

local function placeButton()
    local map = _G.Minimap
    if not button or not map or not ns.db then return end
    if ownedByCollector() then return end
    local mw = map.GetWidth and map:GetWidth() or 140
    local mh = map.GetHeight and map:GetHeight() or 140
    if not ns.PlainNum(mw) or not ns.PlainNum(mh) or mw <= 0 or mh <= 0 then return end
    local deg = tonumber(ns.db.minimap.angle) or 215
    local rad = math.rad(deg)
    local x, y = math.cos(rad), math.sin(rad)
    local w, h = mw * 0.5 + 5, mh * 0.5 + 5
    local shape = "ROUND"
    if type(_G.GetMinimapShape) == "function" then
        local okS, s = pcall(_G.GetMinimapShape)
        if okS and ns.PlainStr(s) and s ~= "" then shape = s end
    end
    local quarter = (x < 0 and 2 or 1) + (y > 0 and 2 or 0)
    local round = SHAPES_ROUND[shape]
    if round and round[quarter] then
        x, y = x * w, y * h
    else
        local dw, dh = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
        x = math.max(-w, math.min(x * dw, w))
        y = math.max(-h, math.min(y * dh, h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", map, "CENTER", x, y)
    selfPlaced, wasReparented = true, false
end

local function syncStatusDot()
    if not button or not button.statusDot or not ns.Tracker then return end
    local state = ns.Tracker.GetSessionDotState and ns.Tracker.GetSessionDotState() or "ready"
    if button._dotState == state then return end
    button._dotState = state
    if state == "running" then
        button.statusDot:SetVertexColor(C.ok[1], C.ok[2], C.ok[3], 1)
        button.statusKey:Show()
        button.statusDot:Show()
    elseif state == "paused" then
        button.statusDot:SetVertexColor(C.amber[1], C.amber[2], C.amber[3], 1)
        button.statusKey:Show()
        button.statusDot:Show()
    else
        button.statusKey:Hide()
        button.statusDot:Hide()
    end
end

-- A data bar opens, places and shows the tooltip itself and only asks for the lines.
local function fillTooltip(tip, withDrag)
    local L = ns.L
    local chatIcon = (ns.Media and ns.Media.CHAT_ICON) or "Interface\\AddOns\\HIVEFarm\\Media\\Brand\\icon-64"
    UI.TipHeader(tip, ns.TITLE, C.gold, ns.VERSION, C.text3, chatIcon)

    -- Live session & lockout summary
    local now = ns.Now()
    if ns.Tracker and ns.Tracker.GetStats then
        local st = ns.Tracker.GetStats(now)
        local isPaused = (not st.running) and (st.hasData or st.autoPauseReason ~= nil)
        local statusTxt, statusCol
        if st.running then
            statusTxt = ("%s · %s"):format(L.STATUS_ACTIVE, ns.FormatDuration(st.elapsed, true))
            statusCol = C.okText
        elseif isPaused then
            statusTxt = ("%s · %s"):format(L.PAUSED, ns.FormatDuration(st.elapsed, true))
            statusCol = C.amber
        else
            statusTxt = L.READY
            statusCol = C.text3
        end
        UI.TipRow(tip, L.SESSION_LABEL, statusTxt, C.text2, statusCol)

        if st.hasData or st.running or isPaused then
            local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
            local gph = useNet and st.netGph or st.gph
            local total = useNet and st.net or st.gross
            local star = st.ahEstCopper > 0 and "*" or ""
            UI.TipRow(tip, L.TIP_MINIMAP_EARNINGS,
                (st.elapsed >= 60 and ns.FormatGPH(gph) .. L.GPH_SUFFIX .. star .. " · " or "") .. ns.FormatGold(total, true) .. star,
                C.text2, UI.MoneyColor(total, true))
            UI.AddBreakdown(tip, st)
            if st.pendingCount > 0 then UI.TipRow(tip, L.PRICE_PENDING, tostring(st.pendingCount), C.text2, C.amber) end
        end
    end

    if ns.Lockouts and ns.Lockouts.GetSlots then
        local _, lockCount, _, nextIn = ns.Lockouts.GetSlots(now)
        local lc = (lockCount >= CAP and C.emberRim) or (lockCount >= CAP - 1 and C.amber) or C.text2
        UI.TipRow(tip, L.LOCKOUTS_LABEL, ns.Lockouts.CountText(lockCount, nextIn), C.text2, lc)
    end

    UI.TipSpacer(tip)
    UI.TipHint(tip, L.TIP_KEY_LCLICK, L.TIP_ACT_SHOW_HUD)
    UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_MENU)
    UI.TipHint(tip, L.TIP_KEY_SHIFT, L.TIP_ACT_SWAP)
    if withDrag then
        UI.TipHint(tip, L.TIP_KEY_DRAG, L.TIP_ACT_DRAG)
    end
end

local function showTooltip(owner, anchor, withDrag)
    local tip = _G.GameTooltip
    if not tip or not owner then return end
    tip:SetOwner(owner, anchor or UI.TipAnchor(owner, "SIDE"))
    tip:ClearLines()
    fillTooltip(tip, withDrag)
    tip:Show()
end

local function handleClick(btn)
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        if ns.HUD then ns.HUD.SwapMode() end
    elseif btn == "RightButton" then
        if ns.Window then ns.Window.Toggle() end
    else
        if ns.HUD then ns.HUD.Toggle() end
    end
end

local function build()
    local map = _G.Minimap
    if button or type(CreateFrame) ~= "function" or not map then return end
    button = CreateFrame("Button", "HIVEFarmMinimapButton", map)
    button:SetSize(36, 36)
    button:SetFrameStrata("MEDIUM")
    if map.GetFrameLevel and button.SetFrameLevel then
        button:SetFrameLevel((map:GetFrameLevel() or 1) + 8)
    end
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    -- Standalone chrome: smooth round obsidian plate + thin circular ring (matches HIVE Guild Tools / Combat)
    local plate = UI.Unsnap(button:CreateTexture(nil, "BACKGROUND"))
    plate:SetAllPoints(button)
    ns.Media.SetTex(plate, ns.Media.CIRCLE)
    plate:SetVertexColor(C.void[1], C.void[2], C.void[3], 0.96)

    local ring = UI.Unsnap(button:CreateTexture(nil, "BORDER"))
    ring:SetAllPoints(button)
    ns.Media.SetTex(ring, ns.Media.RING)
    ring:SetVertexColor(C.edge2[1], C.edge2[2], C.edge2[3], 0.92)

    local icon = UI.Unsnap(button:CreateTexture(nil, "ARTWORK"))
    ns.Media.SetTex(icon, ns.Media.ICON_ROUND)

    -- Circular hover sheen standalone. In a collector the icon stays plain, as in the other HIVE addons.
    local hoverGlow = UI.Unsnap(button:CreateTexture(nil, "ARTWORK", nil, 1))
    hoverGlow:SetAllPoints(icon)
    ns.Media.SetTex(hoverGlow, ns.Media.CIRCLE)
    hoverGlow:SetVertexColor(1, 1, 1, 0.08)
    hoverGlow:Hide()

    button.plate = plate
    button.ring = ring
    button.icon = icon
    button.hoverGlow = hoverGlow

    -- Session status inside the ring, beside the horse.
    local statusKey = UI.Unsnap(button:CreateTexture(nil, "OVERLAY"))
    statusKey:SetSize(5, 5)
    statusKey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -3, -12)
    ns.Media.SetTex(statusKey, ns.Media.CIRCLE)
    statusKey:SetVertexColor(0, 0, 0, 0.95)
    statusKey:Hide()

    local statusDot = UI.Unsnap(button:CreateTexture(nil, "OVERLAY", nil, 1))
    statusDot:SetSize(3, 3)
    statusDot:SetPoint("CENTER", statusKey, "CENTER", 0, 0)
    ns.Media.SetTex(statusDot, ns.Media.CIRCLE)
    statusDot:Hide()
    button.statusKey = statusKey
    button.statusDot = statusDot

    button._hovered = false
    button._pressed = false
    button._texMode = nil

    local function syncVisuals(resized)
        -- Collectors set their own crop and anchors after sizing the button.
        -- Leave those in place through hover, clicks and reopening the flyout.
        if not resized and (button._compact or ownedByCollector()) then return end
        local w = button.GetWidth and button:GetWidth() or 36
        local h = button.GetHeight and button:GetHeight() or 36
        local size = math.min(w, h)
        local compact = size < 30
        button._compact = compact
        local pressY = button._pressed and -1 or 0
        local mode = compact and "compact" or "standalone"

        if button._texMode ~= mode then
            button._texMode = mode
            plate:SetShown(not compact)
            ring:SetShown(not compact)
            hoverGlow:ClearAllPoints()
            if compact then
                ns.Media.SetTex(icon, ns.Media.CHAT_ICON)
                hoverGlow:SetAllPoints(button)
                hoverGlow:SetColorTexture(1, 1, 1, 0)
                hoverGlow:SetVertexColor(1, 1, 1, 1)
                statusKey:SetSize(4, 4)
                statusKey:ClearAllPoints()
                statusKey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -6)
                statusDot:SetSize(3, 3)
            else
                ns.Media.SetTex(icon, ns.Media.ICON_ROUND)
                hoverGlow:SetAllPoints(icon)
                ns.Media.SetTex(hoverGlow, ns.Media.CIRCLE)
                hoverGlow:SetVertexColor(1, 1, 1, 0.08)
                statusKey:SetSize(5, 5)
                statusKey:ClearAllPoints()
                statusKey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -3, -12)
                statusDot:SetSize(3, 3)
            end
        end

        -- Same artwork bounds as HIVE Combat and Guild Tools at every size.
        local inset = compact and math.max(1, math.floor(size * 0.06 + 0.5)) or math.floor(size / 18)
        if resized then icon:SetTexCoord(0, 1, 0, 1) end
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", inset, -inset + pressY)
        icon:SetPoint("BOTTOMRIGHT", -inset, inset + pressY)
        if not compact then
            if button._hovered then
                plate:SetVertexColor(C.stone[1], C.stone[2], C.stone[3], 0.98)
                ring:SetVertexColor(C.ember[1], C.ember[2], C.ember[3], 0.95)
            else
                plate:SetVertexColor(C.void[1], C.void[2], C.void[3], 0.96)
                ring:SetVertexColor(C.edge2[1], C.edge2[2], C.edge2[3], 0.92)
            end
        end
        hoverGlow:SetShown((not compact) and button._hovered)
    end
    function button:Fit() syncVisuals(true) end
    button:SetScript("OnSizeChanged", button.Fit)
    button:Fit()

    -- Keep EllesmereUI flyout child boxes behind our icon after clicks (prevents grayed-out icon bug)
    button:SetScript("PostClick", function(self)
        if not self.GetChildren or not self.GetFrameLevel then return end
        local level = math.max(0, (self:GetFrameLevel() or 1) - 1)
        for _, child in ipairs({ self:GetChildren() }) do
            if child.SetFrameLevel then child:SetFrameLevel(level) end
        end
    end)

    button:SetScript("OnClick", function(_, btn) handleClick(btn) end)
    button:SetScript("OnMouseDown", function()
        button._pressed = true
        syncVisuals()
    end)
    button:SetScript("OnMouseUp", function()
        button._pressed = false
        syncVisuals()
    end)
    button:SetScript("OnHide", function(self)
        button._pressed = false
        button._hovered = false
        self:SetScript("OnUpdate", nil)
        syncVisuals()
    end)
    button:SetScript("OnShow", function()
        placeButton()
        syncVisuals()
    end)
    button:SetScript("OnEnter", function(self)
        button._hovered = true
        syncVisuals()
        showTooltip(self, nil, not ownedByCollector())
    end)
    button:SetScript("OnLeave", function()
        button._pressed = false
        button._hovered = false
        syncVisuals()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    button:SetScript("OnDragStart", function(self)
        if ownedByCollector() then return end
        if _G.GameTooltip then _G.GameTooltip:Hide() end
        self:SetScript("OnUpdate", function()
            if not _G.Minimap or not _G.Minimap.GetCenter or not GetCursorPosition or ownedByCollector() then return end
            local mx, my = _G.Minimap:GetCenter()
            local scale = (_G.Minimap.GetEffectiveScale and _G.Minimap:GetEffectiveScale()) or 1
            local cx, cy = GetCursorPosition()
            if not (ns.PlainNum(mx) and ns.PlainNum(my) and ns.PlainNum(cx) and ns.PlainNum(cy) and ns.PlainNum(scale) and scale > 0) then
                return
            end
            cx, cy = cx / scale, cy / scale
            local angle = math.deg(math.atan2(cy - my, cx - mx))
            if ns.db then ns.db.minimap.angle = angle end
            placeButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    if type(map.HookScript) == "function" then
        pcall(map.HookScript, map, "OnSizeChanged", function() placeButton() end)
    end

    M.Refresh()
end

function M.Refresh()
    if not button or not ns.db then return end
    button:SetShown(ns.db.minimap.show and true or false)
    if ns.db.minimap.show then placeButton() end
    syncStatusDot()
end

-- AddonCompartment globals (referenced in HIVEFarm.toc)
function HIVEFarm_OnAddonCompartmentClick(_, btn)
    handleClick(btn or "LeftButton")
end

function HIVEFarm_OnAddonCompartmentEnter(_, menuBtn)
    showTooltip(menuBtn, nil, false)
end

function HIVEFarm_OnAddonCompartmentLeave()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

-- LibDataBroker comes with every data bar, so there is none in this addon. Without a bar nothing happens here.
local broker
local function buildBroker()
    local stub = _G.LibStub
    if broker or not stub then return end
    local ok, lib = pcall(stub, "LibDataBroker-1.1", true)
    if not ok or type(lib) ~= "table" or type(lib.NewDataObject) ~= "function" then return end
    local made, obj = pcall(lib.NewDataObject, lib, "HIVE Farm", {
        type = "data source",
        label = "HIVE Farm",
        tocname = ns.NAME,
        icon = ns.Media.CHAT_ICON,
        text = ns.L.READY,
        OnClick = function(_, btn) handleClick(btn) end,
        OnTooltipShow = function(tip) if tip and tip.AddLine then fillTooltip(tip) end end,
    })
    if made then broker = obj end
end

-- Gold per hour as the HUD shows it. The library wakes the bars only when the text is a new one.
local brokerQueued, brokerDirty = false, false

function M.RefreshBroker(now)
    brokerDirty = false
    if not broker or not ns.db then return end
    local L, state = ns.L, ns.Tracker.GetSessionDotState()
    if state == "ready" then
        broker.text = L.READY
        return
    end
    local _, elapsed, gph, netGph, _, net, _, estimate = ns.Tracker.GetLiveRates(now)
    local prices = ns.db.prices
    if prices.deductRepairs or prices.deductConsumables then gph = netGph end
    local mark = estimate > 0 and "*" or ""
    local text = elapsed >= 60 and ns.FormatGPH(gph) .. L.GPH_SUFFIX .. mark
        or ns.FormatGold(net, true) .. mark .. " · " .. ns.FormatDuration(elapsed)
    broker.text = text
        .. (state == "paused" and " · " .. L.PAUSED or "")
end

local function flushBroker()
    brokerQueued = false
    if brokerDirty then M.RefreshBroker() end
end

ns.On("LOGIN", function()
    build()
    buildBroker()
    M.RefreshBroker()
end)
ns.On("TRACKER_UPDATED", function(reason)
    syncStatusDot()
    if reason == "loot" or reason == "money" or reason == "itemData" then
        if not broker then return end
        brokerDirty = true
        if not brokerQueued then
            if C_Timer and type(C_Timer.After) == "function" then
                brokerQueued = true
                C_Timer.After(0, flushBroker)
            else
                M.RefreshBroker()
            end
        end
        return
    end
    M.RefreshBroker()
end)
