-- Tour.lua: Compact single-page first-launch overview for HIVE Farm (WoW Forever 16001).
-- Preview clicks leave the active session alone. Both show actions apply the selected style.
-- Builds lazily on first Show(); zero frames at load time, zero OnUpdate, combat-safe login deferral.
local _, ns = ...

local Tour = {}
ns.Tour = Tour

local UI = ns.UI
local C = UI.COLOR

local CARD_W = 512
local CARD_MIN_H = 300
local PAD_X = 20
local SEG_H = 32
local STAGE_H = 300
local STAGE_Y = 66 + SEG_H + 6

local frame
local built = false
local pendingOnCombatEnd = false
local selectedMode = "compact"
local preview = "run" -- run, paused or ready. Never a real session.
local buildSample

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
    if not fresh() then return end
    Tour.Dismiss(true)
    if fresh() then ns.Tracker.StartSession() end
end

local function layoutCard()
    if not frame then return end
    local L = ns.L
    local isMicro = (selectedMode == "micro")

    local ready = fresh()
    frame.startBtn:SetShown(ready)
    frame.showHudBtn:SetStyle(ready and "stone" or "go")
    frame.showHudBtn:ClearAllPoints()
    if ready then
        frame.showHudBtn:SetPoint("RIGHT", frame.startBtn, "LEFT", -8, 0)
    else
        frame.showHudBtn:SetPoint("RIGHT", frame.foot, "RIGHT", -16, 0)
    end
    local showReady = preview == "ready"
    frame.hint:SetText(ready and L.TOUR_START or L.TOUR_EXAMPLE)

    local key = isMicro and "demoMicro" or "demoCompact"
    if not frame[key] then frame[key] = buildSample(frame.demo, isMicro) end
    local sample = frame[key]
    if frame.active and frame.active ~= sample then frame.active:Hide() end
    frame.active = sample
    sample:Show()
    sample:SetHeight(isMicro and (showReady and 34 or 58) or (showReady and 146 or 268))
    sample.ready:SetShown(showReady)
    sample.example:SetShown(not showReady)
    UI.StylePlayback(sample.playBtn, preview == "run", preview == "paused", false, isMicro)
    if not isMicro then
        sample.newBtn:SetSoftDisabled(showReady)
        local state = preview == "paused" and C.amber or C.ok
        UI.Tint(sample.dot, state)
        UI.Tint(sample.stateLine, state, 0.9)
        sample.time:SetText(preview == "paused" and L.PAUSED or "00:30:00")
    end

    -- Center the run portrait on the hinted digits at the current UI scale.
    local px = UI.Pixel(sample)
    local fontPixels = math.floor(sample.timeSize / px + 0.5)
    -- Our own cut for 13 px already stands lower, the Korean game font does not.
    local lift = (fontPixels == 26 or fontPixels == 13 and ns.isKorean) and px or 0
    -- At 24 px the micro digits span 17 rows. Give the 34 px portrait one
    -- extra pixel below its top edge so both centers fall on a pixel center.
    local extra = isMicro and fontPixels == 24 and px or 0
    sample.runIcon:SetSize(sample.iconSize + extra, sample.iconSize + extra)
    sample.runIcon:ClearAllPoints()
    sample.runIcon:SetPoint("RIGHT", sample.runTime, "LEFT", isMicro and -5 or -6, lift - extra / 2)
    if frame.modeSeg and frame.modeSeg.Sync then
        frame.modeSeg:Sync()
    end

    local height = STAGE_Y + STAGE_H + 8 + textH(frame.hint, 17) + 15 + 56
    frame:SetHeight(height)
    if not frame.placed then
        -- Switching the example keeps the selector and both actions in place.
        frame:SetPoint("TOP", UIParent, "CENTER", 0, height / 2)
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

local function playSample()
    preview = preview == "run" and "paused" or "run"
    layoutCard()
end

local function resetSample()
    preview = "ready"
    layoutCard()
end

-- Client icons and fixed examples, independent of the item cache, bags and
-- price sources. The little sort button only moves these three rows.
local function sampleLoot(d, parent)
    local L = ns.L
    local title = UI.Text(parent, 12, C.text2, "strong")
    title:SetPoint("LEFT", parent, "TOPLEFT", 12, -180)
    title:SetText(L.SEC_LOOT)
    local function row(icon, name, quality, count, value)
        local line = CreateFrame("Frame", nil, parent)
        line:SetSize(262, 22)
        local item = UI.ItemIcon(line, 18)
        item:SetPoint("LEFT")
        ns.Media.SetTex(item, icon)
        local label = UI.Text(line, 12, C.text, "body")
        label:SetPoint("LEFT", item, "RIGHT", 7, 0)
        label:SetTextColor(UI.QualityTextColor(quality))
        ns.Media.SetText(label, name .. (count and "  |cffafb9c8×" .. count .. "|r" or ""))
        local amount = UI.Text(line, 13, C.gold, "num")
        amount:SetPoint("RIGHT")
        amount:SetText(ns.FormatGold(value, true))
        return line
    end
    local gem = row(134104, L.TOUR_EMERALD, 3, nil, 45000)
    local cloth = row(132903, L.TOUR_CLOTH, 1, 34, 40800)
    local ruby = row(134129, L.TOUR_RUBY, 2, 2, 36000)
    local function order(latest)
        local first, last = latest and ruby or gem, latest and gem or ruby
        first:ClearAllPoints()
        last:ClearAllPoints()
        first:SetPoint("LEFT", parent, "TOPLEFT", 12, -203)
        last:SetPoint("LEFT", parent, "TOPLEFT", 12, -249)
        d.sortBtn:Sync(latest)
    end
    cloth:SetPoint("LEFT", parent, "TOPLEFT", 12, -226)
    d.sortBtn = UI.LootSortButton(parent, false, order)
    d.sortBtn:SetPoint("LEFT", title, "RIGHT", 1, 0)
    order(false)
end

local function sampleTip(self)
    ns.HUD.View.showTip(self, ns.L.TOUR_PREVIEW, ns.L.TOUR_EXAMPLE)
end

local function markSample(b)
    b:HookScript("OnEnter", sampleTip)
    b:HookScript("OnLeave", ns.HUD.View.hideTip)
end

-- Keep real menu and dismiss actions outside the example.
function buildSample(parent, micro)
    local L = ns.L
    local d = CreateFrame("Frame", nil, parent)
    local w = micro and 272 or 286
    d:SetWidth(w)
    d:SetPoint("CENTER", parent, "CENTER")
    UI.OuterKeyline(d, 0.90)
    UI.Slab(d, C.void, 0.97, C.edge)
    UI.Sheen(d, micro and 30 or 42)
    local example = CreateFrame("Frame", nil, d)
    example:SetAllPoints(d)
    d.example = example
    local ready = CreateFrame("Frame", nil, d)
    ready:SetAllPoints(d)
    d.ready = ready
    local function rule(y)
        local tex = example:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", 10, -y)
        tex:SetSize(w - 20, 1)
        UI.SetColor(tex, C.edge, 0.8)
    end
    local function text(owner, x, y, label, size, color, style)
        local fs = UI.Text(owner, size, color, style or "num")
        local point = x < 0 and "RIGHT" or "LEFT"
        fs:SetPoint(point, d, x < 0 and "TOPRIGHT" or "TOPLEFT", x, -y)
        ns.Media.SetText(fs, label)
        return fs
    end
    local midY = micro and 17 or 20
    local logo = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    logo:SetPoint("LEFT", d, "TOPLEFT", 8, -midY)
    d.swapBtn = UI.IconButton(d, 24, micro and "expand" or "collapse", C.text2, C.white, swapPreview, true)
    d.swapBtn:SetPoint("RIGHT", d, "TOPRIGHT", -5, -midY)
    local marker = UI.Caption(d, L.TOUR_PREVIEW, C.text3)
    marker:SetPoint("RIGHT", d.swapBtn, "LEFT", -6, 0)

    local total = ns.FormatGold(180000, true) .. "*"
    local rate = ns.FormatGPH(360000)
    if micro then
        ns.Media.SetHeader(d, logo, nil, "micro")
        d.playBtn = UI.IconButton(d, 20, "play", C.emberRim, C.white, playSample, false)
        d.playBtn:SetPoint("TOPLEFT", 33, -7)
        text(ready, 65, 17, L.READY .. "  ·  0g", 14, C.text)
        text(example, 63, 17, rate .. L.GPH_SUFFIX .. "*", 16, C.gold)
        text(example, 130, 17, total, 12, C.goldCoin)
        rule(32)
    else
        local wm = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
        wm:SetPoint("LEFT", logo, "RIGHT", 7, 0)
        ns.Media.SetHeader(d, logo, wm, "compact")
        text(d, 106, 20, L.ADDON_SUB, 17, C.gold, "title")
        text(ready, 12, 54, L.READY, 13, C.text)
        text(ready, 12, 77, "0g", 28, C.text3)
        d.dot = UI.Disc(example, 6)
        d.dot:SetPoint("LEFT", d, "TOPLEFT", 12, -54)
        d.time = text(example, 25, 54, "00:30:00", 13, C.text)
        text(example, -12, 54, L.BAGS_LOW:format(4), 12, C.amber)
        local gph = text(example, 12, 78, rate, 28, C.gold)
        local unit = UI.Text(example, 13, C.text3, "body")
        unit:SetPoint("BOTTOMLEFT", gph, "BOTTOMRIGHT", 2, 4)
        unit:SetText(L.GPH_SUFFIX .. "*")
        text(example, -12, 78, total, 18, C.goldCoin)
        d.playBtn = UI.ActionButton(d, 170, 28, "pause", L.BTN_PAUSE, "stone", playSample)
        d.playBtn:SetPoint("TOPLEFT", 12, -103)
        d.newBtn = UI.ActionButton(d, 86, 28, "plus", L.BTN_NEW_SHORT, "stone", resetSample)
        d.newBtn:SetPoint("LEFT", d.playBtn, "RIGHT", 6, 0)
        rule(40)
        d.stateLine = UI.StateLine(example)
        d.stateLine:SetPoint("TOPLEFT", 10, -40)
        rule(138)
        rule(166)
        sampleLoot(d, example)
    end

    markSample(d.playBtn)
    if d.newBtn then markSample(d.newBtn) end
    local y = micro and 45 or 152
    d.timeSize = micro and 12 or 13
    d.runTime = text(example, micro and 30 or 37, y, "09:42", d.timeSize, C.text)
    d.iconSize = micro and 17 or 19
    d.runIcon = UI.ItemIcon(example, d.iconSize)
    ns.Media.SetZone(d.runIcon, L.TOUR_ZONE, 289)
    if not micro then text(example, 83, y, L.TOUR_ZONE, 12, C.text2, "body") end
    text(example, -12, y, "4/5", d.timeSize, C.amber)
    ns.HUD.View.updatePips(ns.HUD.View.makePips(example, true, "TOPLEFT", w - 99, -y), 4, false)
    return d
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
    UI.Sheen(head, 50)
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

    f.heading = UI.Text(f, 25, C.text, "title")
    f.heading:SetPoint("CENTER", head, "CENTER", 24, 0)
    f.heading:SetText((ns.Upper(L.TOUR_TITLE)))

    f.modeSeg = UI.Segmented(f, contentW, SEG_H, {
        { value = "compact", label = L.MODE_COMPACT, icon = "tile" },
        { value = "micro",   label = L.MODE_MICRO, icon = "micro" },
    }, function() return selectedMode end, function(v)
        Tour.SelectMode(v)
    end)

    f.demo = CreateFrame("Frame", nil, f)
    f.demo:SetSize(CARD_W - 2, STAGE_H)
    f.modeSeg:SetPoint("TOPLEFT", PAD_X, -66)
    f.demo:SetPoint("TOPLEFT", 1, -STAGE_Y)
    local scene = UI.Unsnap(f.demo:CreateTexture(nil, "BACKGROUND"))
    scene:SetAllPoints(f.demo)
    ns.Media.SetTex(scene, ns.Media.TOUR)

    f.hint = UI.Text(f, 13, C.text2, "body")
    f.hint:SetWordWrap(true)
    f.hint:SetPoint("TOPLEFT", PAD_X, -STAGE_Y - STAGE_H - 8)
    f.hint:SetWidth(contentW - 116)
    f.hint:SetJustifyH("LEFT")

    -- Opening the menu leaves the current HUD and session untouched.
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(56)

    local footRule = foot:CreateTexture(nil, "ARTWORK")
    footRule:SetPoint("TOPLEFT", 0, 0)
    footRule:SetPoint("TOPRIGHT", 0, 0)
    footRule:SetHeight(1)
    UI.SetColor(footRule, C.edge, 0.50)

    f.menuBtn = shortcut(f, 104, "gear", L.TOUR_MENU, "/hf", openMenu)
    f.menuBtn:SetPoint("LEFT", f.hint, "RIGHT", 12, 0)

    f.foot = foot
    f.startBtn = UI.Button(foot, 178, 32, L.TOUR_GO, "go", start)
    f.startBtn:SetPoint("RIGHT", foot, "RIGHT", -16, 0)
    f.showHudBtn = UI.Button(foot, 120, 32, L.TOUR_SHOW_HUD, "stone", function()
        Tour.Dismiss(true)
    end)
    f.showHudBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)

    f.laterBtn = UI.Button(foot, 72, 32, L.TOUR_LATER, "ghost", function()
        Tour.Dismiss(false)
    end)
    f.laterBtn:SetPoint("LEFT", foot, "LEFT", 16, 0)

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
    preview = "run"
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
