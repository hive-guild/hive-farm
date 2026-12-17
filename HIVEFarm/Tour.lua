-- Tour.lua: Compact single-page first-launch overview for HIVE Farm (WoW Forever 16001).
-- Preview clicks leave the active session alone. Only Show HUD applies the selected style.
-- Builds lazily on first Show(); zero frames at load time, zero OnUpdate, combat-safe login deferral.
local _, ns = ...

local Tour = {}
ns.Tour = Tour

local UI = ns.UI
local C = UI.COLOR

local CARD_W = 484
local CARD_MIN_H = 380
local PAD_X = 20
local SEG_H = 30
local STAGE_H_COMPACT = 228
local STAGE_H_MICRO = 110
local ROW_PAD_Y = 7

local frame
local built = false
local pendingOnCombatEnd = false
local selectedMode = "compact"

local ROWS = {
    { icon = "play", tint = C.ok, key = "TOUR_R1_KEY", txt = "TOUR_R1_TXT" },
    { icon = "coins", tint = C.gold, key = "TOUR_R2_KEY", txt = "TOUR_R2_TXT" },
}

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

local function layoutCard()
    if not frame then return end
    local L = ns.L
    local isMicro = (selectedMode == "micro")
    local stageH = isMicro and STAGE_H_MICRO or STAGE_H_COMPACT

    frame.heading:SetText(L.TOUR_TITLE or "")
    frame.swapHint:SetIcon(isMicro and "expand" or "collapse")
    local y = 80 + frame.swapHint:GetHeight() + 9
    frame.modeSeg:ClearAllPoints()
    frame.modeSeg:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + SEG_H + 10

    frame.demo:SetHeight(stageH)
    frame.demo:ClearAllPoints()
    frame.demo:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + stageH + 12

    for i = 1, #ROWS do
        local row = frame.rows[i]
        local def = ROWS[i]
        row.key:SetText(L[def.key] or "")
        row.desc:SetText(L[def.txt] or "")
        local rowH = math.max(38, textH(row.key, 17) + 3 + textH(row.desc, 16) + ROW_PAD_Y * 2)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
        row:SetHeight(rowH)
        y = y + rowH + (i < #ROWS and 6 or 0)
    end

    frame.demoCompact:SetShown(not isMicro)
    frame.demoMicro:SetShown(isMicro)
    -- Inter SemiBold's hinted digits sit one physical pixel high at these
    -- sizes. Recheck on every open in case the player changed the UI scale.
    local sample = isMicro and frame.demoMicro or frame.demoCompact
    local px = UI.Pixel(sample)
    local fontPixels = math.floor(sample.timeSize / px + 0.5)
    local lift = (fontPixels == 13 or fontPixels == 26) and px or 0
    -- At 24 px the micro digits span 17 rows. Give the 34 px portrait one
    -- extra pixel below its top edge so both centers fall on a pixel center.
    local extra = isMicro and fontPixels == 24 and px or 0
    sample.runIcon:SetSize(sample.iconSize + extra, sample.iconSize + extra)
    sample.runIcon:ClearAllPoints()
    sample.runIcon:SetPoint("RIGHT", sample.runTime, "LEFT", isMicro and -5 or -6, lift - extra / 2)
    if frame.styleDesc then
        frame.styleDesc:SetText(isMicro and (L.TOUR_STYLE_MICRO_DESC or "") or (L.TOUR_STYLE_COMPACT_DESC or ""))
    end
    if frame.modeSeg and frame.modeSeg.Sync then
        frame.modeSeg:Sync()
    end

    local height = math.max(CARD_MIN_H, y + 16 + 46)
    frame:SetHeight(height)
    if not frame.placed then
        -- Center the taller layout. Grow downwards so the selector and the
        -- hint do not move away from the mouse when switching back and forth.
        local fullHeight = height + STAGE_H_COMPACT - stageH
        frame:SetPoint("TOP", UIParent, "CENTER", 0, fullHeight / 2)
        frame.placed = true
    end
end

-- Hints are real buttons. Put the matching HUD control first and keep its
-- slash shortcut available as a secondary label.
local function shortcut(parent, width, icon, caption, command, click, primary)
    local b = UI.IconButton(parent, 24, icon, primary and C.gold or C.text2, C.white, click, true)
    b:SetWidth(width)
    b.ico:ClearAllPoints()
    b.ico:SetPoint("LEFT", b, "LEFT", 4, 0)
    b.command = UI.Text(b, 12, C.text3, "body")
    b.command:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.command:SetText(command)
    b.caption = UI.Text(b, primary and 14 or 13, C.text2, "body")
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
    local w, h = micro and 272 or 286, micro and 58 or 178
    d:SetSize(w, h)
    local midY = micro and 17 or 21
    d:SetPoint("TOP", parent, "TOP", 0, midY - 31)
    UI.OuterKeyline(d, 0.75)
    UI.Slab(d, C.night, 0.99, C.edge)
    UI.AddSheen(d, 24)

    local function bar(x, y, width, height, color)
        local tex = d:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", x, -y)
        tex:SetSize(width, height)
        UI.SetColor(tex, color, 0.95)
    end
    local function text(x, y, label, size, color, style)
        local fs = UI.Text(d, size, color, style or "num")
        local point = x < 0 and "TOPRIGHT" or "TOPLEFT"
        fs:SetPoint(point, d, point, x, -y)
        fs:SetText(label)
    end
    local function icon(x, y, name, color, size)
        local tex = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
        tex:SetSize(size or 12, size or 12)
        tex:SetPoint("TOPLEFT", x, -y)
        ns.Media.SetIcon(tex, name)
        tex:SetVertexColor(color[1], color[2], color[3], 1)
    end
    bar(1, 1, w - 2, 2, C.ember)
    local logo = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    logo:SetPoint("TOPLEFT", 8, -8)
    if micro then ns.Media.SetHeader(d, logo, nil, "micro") end
    -- Both headers share the same click targets despite their different sizes.
    local swapX = 68
    d.swapBtn = UI.IconButton(d, 22, micro and "expand" or "collapse", C.gold, C.white, swapPreview, true)
    d.swapBtn:SetPoint("CENTER", d, "TOP", swapX, -midY)
    d.menuBtn = UI.IconButton(d, 22, "gear", C.text2, C.white, openMenu, true)
    d.menuBtn:SetPoint("LEFT", d.swapBtn, "RIGHT", 4, 0)
    icon(w / 2 + swapX + 52 - 7, midY - 7, "close", C.text3, 14)

    local rate = ns.FormatGPH(960000) .. L.GPH_SUFFIX .. "*"
    local total = ns.FormatGold(480000, true)

    local zone, rowY = "Stratholme", micro and -45 or -154
    d.timeSize = micro and 12 or 13
    d.runTime = UI.Text(d, d.timeSize, C.text, "num")
    d.runTime:SetPoint("LEFT", d, "TOPLEFT", micro and 30 or 37, rowY)
    d.runTime:SetText("09:42")
    d.iconSize = micro and 17 or 19
    d.runIcon = UI.ItemIcon(d, d.iconSize)
    ns.Media.SetZone(d.runIcon, zone, 329)
    local count = UI.Text(d, d.timeSize, C.amber, "num")
    count:SetPoint("RIGHT", d, "TOPRIGHT", micro and -42 or -14, rowY)
    count:SetText("4/5")

    if micro then
        icon(37, 11, "pause", C.gold)
        bar(56, 10, 1, 14, C.edge2)
        text(64, 8, rate, 15, C.gold)
        text(139, 10, total, 12, C.goldCoin)
        bar(8, 31, w - 16, 1, C.edge)
        for i = 1, 5 do bar(131 + 12 * i, 42, 10, 6, i < 5 and C.gold or C.edge) end
        icon(w - 26, 39, "lock", C.text3)
    else
        local wm = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
        wm:SetPoint("LEFT", logo, "RIGHT", 7, 0)
        ns.Media.SetHeader(d, logo, wm, "compact")
        text(108, 13, L.ADDON_SUB, 13, C.text2, "caps")
        bar(1, 40, w - 2, 1, C.edge)
        bar(12, 51, 6, 6, C.ok)
        text(25, 46, "00:30:00", 13, C.text)
        text(12, 65, "96g", 26, C.gold)
        text(67, 76, L.GPH_SUFFIX .. "*", 13, C.text3, "body")
        text(-12, 67, total, 16, C.goldCoin)
        text(-12, 88, L.SESSION_LABEL, 12, C.text3, "body")
        text(12, 106, L.STATS_SORT_SAFE .. " 18g   ·   " .. L.HUD_EST .. " 30g", 13, C.text2, "body")
        bar(12, 131, w - 24, 1, C.edge)
        local name = UI.Text(d, 13, C.text2, "body")
        name:SetPoint("LEFT", d.runTime, "RIGHT", 10, 0)
        name:SetText(zone)
    end
    return d
end

local function buildPreviewStage(parent, width)
    -- Direct on tour obsidian with a single bottom hairline (zero nested inner box/band)
    local stage = CreateFrame("Frame", nil, parent)
    stage:SetSize(width, STAGE_H_COMPACT)

    local botLine = stage:CreateTexture(nil, "ARTWORK")
    botLine:SetPoint("BOTTOMLEFT", 0, 0)
    botLine:SetPoint("BOTTOMRIGHT", 0, 0)
    botLine:SetHeight(1)
    UI.SetColor(botLine, C.edge, 0.50)

    local compact = buildSample(stage, false)
    local micro = buildSample(stage, true)

    local desc = UI.Text(stage, 12, C.text2, "body")
    desc:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 12, 10)
    desc:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -12, 10)
    desc:SetJustifyH("CENTER")
    desc:SetWordWrap(true)

    return stage, compact, micro, desc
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
    UI.Slab(f, C.night, 0.98, C.edge)
    UI.AddSheen(f, 44)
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

    -- 2px HIVE-Ember top accent
    local accent = f:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    UI.SetColor(accent, C.ember, 0.95)

    -- Calm header (40px)
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -3)
    head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -3)
    head:SetHeight(40)

    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints(head)
    UI.SetColor(headBg, C.void, 0.78)

    local headRule = head:CreateTexture(nil, "ARTWORK")
    headRule:SetPoint("BOTTOMLEFT", 16, 0)
    headRule:SetPoint("BOTTOMRIGHT", -16, 0)
    headRule:SetHeight(1)
    UI.SetColor(headRule, C.edge, 0.50)

    local icon = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    icon:SetPoint("LEFT", head, "LEFT", 14, 0)

    local wm = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    wm:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    ns.Media.SetHeader(head, icon, wm, "window")

    local sub = UI.Text(head, 13, C.text2, "caps")
    sub:SetPoint("LEFT", wm, "RIGHT", 7, 0)
    sub:SetText(L.ADDON_SUB)

    f.closeBtn = UI.IconButton(head, 24, "close", C.text3, C.emberRim, function()
        Tour.Dismiss(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", head, "RIGHT", -10, 0)

    -- Compact single-page body
    local contentW = CARD_W - PAD_X * 2

    f.heading = UI.Text(f, 19, C.white, "strong")
    f.heading:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X, -54)
    f.heading:SetWidth(contentW)
    f.heading:SetJustifyH("LEFT")

    f.swapHint = shortcut(f, contentW + 8, "collapse", L.TOUR_LEAD, "/hf swap", swapPreview, true)
    f.swapHint:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X - 4, -80)

    -- Unified calm stone segmented switcher
    f.modeSeg = UI.Segmented(f, contentW, SEG_H, {
        { value = "compact", label = L.MODE_COMPACT },
        { value = "micro",   label = L.MODE_MICRO },
    }, function() return selectedMode end, function(v)
        Tour.SelectMode(v)
    end, "stone")

    -- Interactive frameless HUD preview stage
    f.demo, f.demoCompact, f.demoMicro, f.styleDesc = buildPreviewStage(f, contentW)

    -- One hairline between the two help rows.
    f.rows = {}
    local textW = contentW - 44
    for i = 1, #ROWS do
        local def = ROWS[i]
        local row = CreateFrame("Frame", nil, f)
        row:SetWidth(contentW)

        if i > 1 then
            local sep = row:CreateTexture(nil, "ARTWORK")
            sep:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 2)
            sep:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 2)
            sep:SetHeight(1)
            UI.SetColor(sep, C.edge, 0.42)
        end

        local rbar = row:CreateTexture(nil, "ARTWORK")
        rbar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
        rbar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 4)
        rbar:SetWidth(2)
        UI.SetColor(rbar, def.tint, 0.90)

        local bico = UI.Unsnap(row:CreateTexture(nil, "ARTWORK"))
        bico:SetSize(14, 14)
        bico:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -(ROW_PAD_Y + 2))
        ns.Media.SetIcon(bico, def.icon)
        bico:SetVertexColor(def.tint[1], def.tint[2], def.tint[3], 1)

        row.icon = bico

        row.key = UI.Text(row, 14, C.text, "strong")
        row.key:SetPoint("TOPLEFT", row, "TOPLEFT", 36, -ROW_PAD_Y)
        row.key:SetWidth(textW)
        row.key:SetJustifyH("LEFT")

        row.desc = UI.Text(row, 13, C.text2, "body")
        row.desc:SetPoint("TOPLEFT", row.key, "BOTTOMLEFT", 0, -2)
        row.desc:SetWidth(textW)
        row.desc:SetJustifyH("LEFT")
        if row.desc.SetJustifyV then row.desc:SetJustifyV("TOP") end
        row.desc:SetWordWrap(true)

        f.rows[i] = row
    end

    -- Opening the menu leaves the current HUD and session untouched.
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(46)

    local footBg = foot:CreateTexture(nil, "BACKGROUND")
    footBg:SetAllPoints(foot)
    UI.SetColor(footBg, C.void, 0.80)

    local footRule = foot:CreateTexture(nil, "ARTWORK")
    footRule:SetPoint("TOPLEFT", 16, 0)
    footRule:SetPoint("TOPRIGHT", -16, 0)
    footRule:SetHeight(1)
    UI.SetColor(footRule, C.edge, 0.50)

    f.menuBtn = shortcut(foot, 104, "gear", L.TOUR_MENU, "/hf", openMenu)
    f.menuBtn:SetPoint("LEFT", foot, "LEFT", 15, 0)

    f.showHudBtn = UI.Button(foot, 142, 28, L.TOUR_SHOW_HUD, "emerald", function()
        Tour.Dismiss(true)
    end)
    f.showHudBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)

    f.laterBtn = UI.Button(foot, 78, 28, L.TOUR_LATER, "ghost", function()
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
