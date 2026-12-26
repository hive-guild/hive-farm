-- Tour.lua: Compact single-page first-launch overview for HIVE Farm (WoW Forever 16001).
-- Preview clicks leave the active session alone. Both show actions apply the selected style.
-- Builds lazily on first Show(); zero frames at load time, zero OnUpdate, combat-safe login deferral.
local _, ns = ...

local Tour = {}
ns.Tour = Tour

local UI = ns.UI
local C = UI.COLOR

local CARD_W = 484
local CARD_MIN_H = 300
local PAD_X = 20
local SEG_H = 28
local STAGE_H_COMPACT = 172
local STAGE_H_MICRO = 78

local frame
local built = false
local pendingOnCombatEnd = false
local selectedMode = "compact"

local function markSeen()
    if ns.db then
        ns.db.tourSeen = true
    end
end

local function inCombat()
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return true end
    if type(UnitAffectingCombat) == "function" and UnitAffectingCombat("player") then return true end
    return false
end

-- Wrapped height: trust GetStringHeight, but never below lines estimated from unbounded width
local function textH(fs, lineH)
    local h = fs.GetStringHeight and fs:GetStringHeight() or 0
    if not ns.PlainNum(h) or h <= 0 then h = lineH end
    local w = fs.GetWidth and fs:GetWidth() or 0
    local uw = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or 0
    if ns.PlainNum(w) and w > 0 and ns.PlainNum(uw) and uw > 0 then
        h = math.max(h, math.ceil(uw / w) * lineH)
    end
    return math.ceil(h)
end

local function fresh()
    local s = ns.db and ns.db.session
    return not s or (not s.running and not s.startedAt and not s.autoPauseReason)
end

local function start()
    Tour.Dismiss(true)
    if fresh() then ns.Tracker.StartSession() end
end

local function layoutCard()
    if not frame then return end
    local L = ns.L
    local isMicro = (selectedMode == "micro")
    local stageH = isMicro and STAGE_H_MICRO or STAGE_H_COMPACT

    local y = 98
    frame.modeSeg:ClearAllPoints()
    frame.modeSeg:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + SEG_H + 10

    local ready = fresh()
    frame.startBtn:SetShown(ready)
    frame.showHudBtn:ClearAllPoints()
    if ready then
        frame.showHudBtn:SetPoint("RIGHT", frame.startBtn, "LEFT", -6, 0)
    else
        frame.showHudBtn:SetPoint("RIGHT", frame.foot, "RIGHT", -14, 0)
    end
    if ready and isMicro then stageH = 56 end
    frame.demo:SetHeight(stageH)
    frame.demo:ClearAllPoints()
    frame.demo:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + stageH + 12

    frame.hint:SetText(ready and L.TOUR_START or L.TOUR_EXAMPLE)
    frame.hint:ClearAllPoints()
    frame.hint:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + textH(frame.hint, 17) + 6

    frame.demoCompact:SetShown(not isMicro)
    frame.demoMicro:SetShown(isMicro)
    -- Inter SemiBold's hinted digits sit one physical pixel high at these
    -- sizes. Recheck on every open in case the player changed the UI scale.
    local sample = isMicro and frame.demoMicro or frame.demoCompact
    sample:SetHeight(isMicro and (ready and 34 or 58) or 152)
    sample.ready:SetShown(ready)
    sample.example:SetShown(not ready)
    local px = UI.Pixel(sample)
    local fontPixels = math.floor(sample.timeSize / px + 0.5)
    local lift = (fontPixels == 13 or fontPixels == 26) and px or 0
    -- At 24 px the micro digits span 17 rows. Give the 34 px portrait one
    -- extra pixel below its top edge so both centers fall on a pixel center.
    local extra = isMicro and fontPixels == 24 and px or 0
    sample.runIcon:SetSize(sample.iconSize + extra, sample.iconSize + extra)
    sample.runIcon:ClearAllPoints()
    sample.runIcon:SetPoint("RIGHT", sample.runTime, "LEFT", isMicro and -5 or -6, lift - extra / 2)
    if frame.modeSeg and frame.modeSeg.Sync then
        frame.modeSeg:Sync()
    end

    local height = math.max(CARD_MIN_H, y + 16 + 46)
    frame:SetHeight(height)
    if not frame.placed then
        -- Center the taller layout. Grow downwards so the selector does not
        -- move away from the mouse when switching back and forth.
        local fullHeight = height + STAGE_H_COMPACT - stageH
        frame:SetPoint("TOP", UIParent, "CENTER", 0, fullHeight / 2)
        frame.placed = true
    end
end

-- A real button with its slash command beside it.
local function shortcut(parent, width, icon, caption, command, click)
    local b = UI.IconButton(parent, 24, icon, C.text2, C.white, click, true)
    b:SetWidth(width)
    b.ico:ClearAllPoints()
    b.ico:SetPoint("LEFT", b, "LEFT", 4, 0)
    b.command = UI.Hint(b, 12)
    b.command:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.command:SetText(command)
    b.caption = UI.Hint(b, 13, C.text2)
    b.caption:SetPoint("LEFT", b.ico, "RIGHT", 6, 0)
    b.caption:SetPoint("RIGHT", b.command, "LEFT", -8, 0)
    b.caption:SetJustifyH("LEFT")
    b.caption:SetWordWrap(false)
    b.caption:SetText(caption)
    return b
end

local function swapPreview()
    Tour.SelectMode(selectedMode == "micro" and "compact" or "micro")
end

local function openMenu()
    Tour.Dismiss(false)
    ns.Window.Show()
end

-- Keep this deliberately small. The sample never touches a real timer, creates
-- a secure button or reads the player's bags. Both styles use the same numbers.
local function buildSample(parent, micro)
    local L = ns.L
    local d = CreateFrame("Frame", nil, parent)
    local w, h = micro and 272 or 286, micro and 58 or 152
    d:SetSize(w, h)
    local midY = micro and 17 or 21
    d:SetPoint("TOP", parent, "TOP", 0, midY - 31)
    UI.OuterKeyline(d, 0.75)
    UI.Slab(d, C.night, 0.99, C.edge)

    local example = CreateFrame("Frame", nil, d)
    example:SetAllPoints(d)
    d.example = example
    local function bar(x, y, width, height, color)
        local tex = example:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", x, -y)
        tex:SetSize(width, height)
        UI.SetColor(tex, color, 0.95)
    end
    local function text(x, y, label, size, color, style)
        local fs = UI.Text(example, size, color, style or "num")
        local point = x < 0 and "TOPRIGHT" or "TOPLEFT"
        fs:SetPoint(point, d, point, x, -y)
        fs:SetText(label)
    end
    local function icon(x, y, name, color, size)
        local tex = UI.Unsnap((name == "close" and d or example):CreateTexture(nil, "ARTWORK"))
        tex:SetSize(size or 12, size or 12)
        tex:SetPoint("TOPLEFT", x, -y)
        ns.Media.SetIcon(tex, name)
        tex:SetVertexColor(color[1], color[2], color[3], 1)
    end
    local logo = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    logo:SetPoint("TOPLEFT", 8, -8)
    if micro then ns.Media.SetHeader(d, logo, nil, "micro") end
    -- Both headers share the same click targets despite their different sizes.
    local swapX = 68
    d.swapBtn = UI.IconButton(d, 22, micro and "expand" or "collapse", C.text2, C.white, swapPreview, true)
    d.swapBtn:SetPoint("CENTER", d, "TOP", swapX, -midY)
    d.menuBtn = UI.IconButton(d, 22, "gear", C.text2, C.white, openMenu, true)
    d.menuBtn:SetPoint("LEFT", d.swapBtn, "RIGHT", 4, 0)
    icon(w / 2 + swapX + 52 - 7, midY - 7, "close", C.text3, 14)

    local ready = CreateFrame("Frame", nil, d)
    ready:SetAllPoints(d)
    d.ready = ready
    local status = UI.Text(ready, micro and 14 or 13, C.text, "strong")
    status:SetPoint("TOPLEFT", micro and 66 or 14, micro and -9 or -49)
    status:SetText(L.READY)
    if micro then
        ready.start = UI.IconButton(ready, 20, "play", C.okText, C.white, start, false)
        ready.start:SetPoint("TOPLEFT", 33, -7)
        ready.start:SetPalette(C.okBg, 0.95, C.ok, C.okText, C.okText, C.white, 0.72)
        status:SetText(L.READY .. "  ·  0g")
    else
        ready.start = UI.ActionButton(ready, 170, 28, "play", L.BTN_START, "stone", start)
        ready.start:SetPoint("TOPLEFT", 12, -110)
        ready.start:SetPalette(C.okBg, ns.HUD.View.PLAY_HOVER_OK, C.ok, C.okText, C.white, C.okText, 0.75)
        local amount = UI.Text(ready, 26, C.text3, "num")
        amount:SetPoint("TOPLEFT", 13, -68)
        amount:SetText("0g")
        local new = UI.ActionButton(ready, 86, 28, "plus", L.BTN_NEW_SHORT, "stone")
        new:SetPoint("LEFT", ready.start, "RIGHT", 6, 0)
        new:SetSoftDisabled(true)
        local sub = UI.Text(ready, 17, C.gold, "title")
        sub:SetPoint("TOPLEFT", 107, -12)
        sub:SetText(L.ADDON_SUB)
    end

    local rate = ns.FormatGPH(960000) .. L.GPH_SUFFIX .. "*"
    local total = ns.FormatGold(480000, true) .. "*"

    local zone, rowY = "Stratholme", micro and -45 or -128
    d.timeSize = micro and 12 or 13
    d.runTime = UI.Text(example, d.timeSize, C.text, "num")
    d.runTime:SetPoint("LEFT", d, "TOPLEFT", micro and 30 or 37, rowY)
    d.runTime:SetText("09:42")
    d.iconSize = micro and 17 or 19
    d.runIcon = UI.ItemIcon(example, d.iconSize)
    ns.Media.SetZone(d.runIcon, zone, 329)
    local count = UI.Text(example, d.timeSize, C.amber, "num")
    count:SetPoint("RIGHT", d, "TOPRIGHT", micro and -42 or -14, rowY)
    count:SetText("4/5")

    if micro then
        icon(37, 11, "pause", C.gold)
        bar(56, 10, 1, 14, C.edge2)
        text(64, 8, rate, 15, C.gold)
        text(131, 10, total, 12, C.goldCoin)
        bar(8, 31, w - 16, 1, C.edge)
        for i = 1, 5 do bar(131 + 12 * i, 42, 10, 6, i < 5 and C.gold or C.edge) end
        icon(w - 26, 39, "lock", C.text3)
    else
        local wm = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
        wm:SetPoint("LEFT", logo, "RIGHT", 7, 0)
        ns.Media.SetHeader(d, logo, wm, "compact")
        text(107, 12, L.ADDON_SUB, 17, C.gold, "title")
        bar(1, 40, w - 2, 1, C.edge)
        bar(12, 51, 6, 6, C.ok)
        text(25, 46, "00:30:00", 13, C.text)
        text(12, 65, "96g", 26, C.gold)
        text(67, 76, L.GPH_SUFFIX .. "*", 13, C.text3, "body")
        text(-12, 67, total, 16, C.goldCoin)
        bar(12, 106, w - 24, 1, C.edge)
        local name = UI.Text(example, 13, C.text2, "body")
        name:SetPoint("LEFT", d.runTime, "RIGHT", 10, 0)
        name:SetText(zone)
    end
    return d
end

local function buildPreviewStage(parent, width)
    local stage = CreateFrame("Frame", nil, parent)
    stage:SetSize(width, STAGE_H_COMPACT)

    local compact = buildSample(stage, false)
    local micro = buildSample(stage, true)

    return stage, compact, micro
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L

    local f = CreateFrame("Frame", "HIVEFarmTour", UIParent)
    f:SetSize(CARD_W, CARD_MIN_H)
    -- Render cleanly above HIVEFarmWindow (DIALOG) even when launched from its footer button
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    if f.SetToplevel then f:SetToplevel(true) end
    -- Hide before hooking OnHide so initial build never sets tourSeen = true prematurely
    f:Hide()
    f:HookScript("OnHide", markSeen)

    UI.OuterKeyline(f, 0.88)
    UI.Slab(f, C.void, 0.98, C.edge)
    UI.MakeDraggable(f, nil, function()
        -- StopMovingOrSizing can choose a center or bottom anchor.
        local x, y = f:GetLeft(), f:GetTop()
        if not ns.PlainNum(x) or not ns.PlainNum(y) then return end
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    end)

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "HIVEFarmTour")
    end

    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    head:SetHeight(52)
    local headRule = head:CreateTexture(nil, "ARTWORK")
    headRule:SetPoint("BOTTOMLEFT", 0, 0)
    headRule:SetPoint("BOTTOMRIGHT", 0, 0)
    headRule:SetHeight(1)
    UI.SetColor(headRule, C.edge, 1)

    local icon = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    icon:SetPoint("LEFT", head, "LEFT", PAD_X - 2, 0)

    local wm = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    wm:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
    ns.Media.SetHeader(head, icon, wm, "window")

    local sub = UI.Text(head, 16, C.gold, "title")
    sub:SetPoint("TOPLEFT", wm, "BOTTOMLEFT", 0, -2)
    sub:SetText(L.ADDON_SUB)

    f.closeBtn = UI.IconButton(head, 24, "close", C.text3, C.emberRim, function()
        Tour.Dismiss(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", head, "RIGHT", -10, 0)

    -- Compact single-page body
    local contentW = CARD_W - PAD_X * 2

    f.heading = UI.Text(f, 26, C.text, "title")
    f.heading:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X, -62)
    f.heading:SetText((ns.Upper(L.TOUR_TITLE)))

    f.modeSeg = UI.Segmented(f, contentW, SEG_H, {
        { value = "compact", label = L.MODE_COMPACT },
        { value = "micro",   label = L.MODE_MICRO },
    }, function() return selectedMode end, function(v)
        Tour.SelectMode(v)
    end)

    -- Interactive frameless HUD preview stage
    f.demo, f.demoCompact, f.demoMicro = buildPreviewStage(f, contentW)

    f.hint = UI.Text(f, 13, C.text2, "body")
    f.hint:SetWidth(contentW)
    f.hint:SetJustifyH("LEFT")
    f.hint:SetWordWrap(true)

    -- Opening the menu leaves the current HUD and session untouched.
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(46)

    local footRule = foot:CreateTexture(nil, "ARTWORK")
    footRule:SetPoint("TOPLEFT", 0, 0)
    footRule:SetPoint("TOPRIGHT", 0, 0)
    footRule:SetHeight(1)
    UI.SetColor(footRule, C.edge, 0.50)

    f.menuBtn = shortcut(foot, 104, "gear", L.TOUR_MENU, "/hf", openMenu)
    f.menuBtn:SetPoint("LEFT", foot, "LEFT", 15, 0)

    f.foot = foot
    f.startBtn = UI.Button(foot, 160, 28, L.TOUR_GO, "ember", start)
    f.startBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)
    f.showHudBtn = UI.Button(foot, 100, 28, L.TOUR_SHOW_HUD, "stone", function()
        Tour.Dismiss(true)
    end)
    f.showHudBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)

    f.laterBtn = UI.Button(foot, 62, 28, L.TOUR_LATER, "ghost", function()
        Tour.Dismiss(false)
    end)
    f.laterBtn:SetPoint("RIGHT", f.showHudBtn, "LEFT", -8, 0)

    frame = f
    built = true
end

function Tour.GetSelectedMode()
    return selectedMode
end

function Tour.SelectMode(mode)
    if mode ~= "compact" and mode ~= "micro" then return end
    selectedMode = mode
    layoutCard()
end

function Tour.Show()
    pendingOnCombatEnd = false
    if ns.db and ns.db.hud and (ns.db.hud.mode == "compact" or ns.db.hud.mode == "micro") then
        selectedMode = ns.db.hud.mode
    else
        selectedMode = "compact"
    end
    if not built then build() end
    if not frame then return end
    layoutCard()
    frame:Show()
    if frame.Raise then frame:Raise() end
end

function Tour.Dismiss(showHud)
    markSeen()
    if frame and frame:IsShown() then
        frame:Hide()
    end
    if showHud and ns.HUD then
        if ns.HUD.SetMode then ns.HUD.SetMode(selectedMode) end
        if ns.HUD.SetShown then ns.HUD.SetShown(true) end
    end
end

function Tour.IsShown()
    return (frame ~= nil and frame:IsShown()) and true or false
end

function Tour.MaybeShowOnLogin()
    if not ns.db or ns.db.tourSeen then
        pendingOnCombatEnd = false
        return false
    end
    if inCombat() then
        pendingOnCombatEnd = true
        return false
    end
    pendingOnCombatEnd = false
    Tour.Show()
    return true
end

ns.On("TRACKER_UPDATED", function()
    if frame and frame:IsShown() and frame.startBtn:IsShown() ~= fresh() then layoutCard() end
end)

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if pendingOnCombatEnd then
            pendingOnCombatEnd = false
            if ns.db and not ns.db.tourSeen then
                Tour.Show()
            end
        end
    end)
    Tour.MaybeShowOnLogin()
end)
