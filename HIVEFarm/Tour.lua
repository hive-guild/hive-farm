-- Tour.lua: Compact single-page first-launch overview for HIVE Farm (WoW Forever 16001).
-- Builds lazily on first Show(); zero frames at load time, zero OnUpdate, combat-safe login deferral.
local _, ns = ...

local Tour = {}
ns.Tour = Tour

local UI = ns.UI
local C = UI.COLOR

local CARD_W = 446
local CARD_MIN_H = 310
local PAD_X = 20
local DEMO_H = 58
local BADGE_SZ = 26

local frame
local built = false
local pendingOnCombatEnd = false

local ROWS = {
    { icon = "gear",    tint = C.gold,     key = "TOUR_R1_KEY", txt = "TOUR_R1_TXT" },
    { icon = "play",    tint = C.ok,       key = "TOUR_R2_KEY", txt = "TOUR_R2_TXT" },
    { icon = "dungeon", tint = C.emberRim, key = "TOUR_R3_KEY", txt = "TOUR_R3_TXT" },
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
    frame.heading:SetText(L.TOUR_TITLE or "")
    frame.lead:SetText(L.TOUR_LEAD or "")

    local y = 76 + textH(frame.lead, 16) + 12
    frame.demo:ClearAllPoints()
    frame.demo:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + DEMO_H + 14

    for i = 1, #ROWS do
        local row = frame.rows[i]
        local def = ROWS[i]
        row.key:SetText(L[def.key] or "")
        row.desc:SetText(L[def.txt] or "")
        local rowH = math.max(BADGE_SZ, textH(row.key, 15) + 2 + textH(row.desc, 15))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
        row:SetHeight(rowH)
        y = y + rowH + (i < #ROWS and 10 or 0)
    end

    frame:SetHeight(math.max(CARD_MIN_H, y + 18 + 46))
end

local function buildDemoStrip(parent, width)
    local d = CreateFrame("Frame", nil, parent)
    d:SetSize(width, DEMO_H)

    local bg = d:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(d)
    UI.SetColor(bg, C.void, 0.92)
    UI.Border(d, C.edge, 0.85)

    local topBar = d:CreateTexture(nil, "ARTWORK")
    topBar:SetPoint("TOPLEFT", d, "TOPLEFT", 1, -1)
    topBar:SetPoint("TOPRIGHT", d, "TOPRIGHT", -1, -1)
    topBar:SetHeight(2)
    UI.SetColor(topBar, C.gold, 0.85)

    -- Row 1: logo + pause badge + GPH + session total | right: swap / gear / close icons
    local r1Y = -17
    local ico = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    ico:SetSize(20, 20)
    ico:SetPoint("LEFT", d, "TOPLEFT", 10, r1Y)
    ns.Media.SetTex(ico, ns.Media.ICON)

    local playBox = CreateFrame("Frame", nil, d)
    playBox:SetSize(20, 20)
    playBox:SetPoint("LEFT", ico, "RIGHT", 6, 0)
    local playBg = playBox:CreateTexture(nil, "BACKGROUND")
    playBg:SetAllPoints(playBox)
    UI.SetColor(playBg, C.stone2, 0.92)
    UI.Border(playBox, C.edge2, 0.75)
    local playIco = UI.Unsnap(playBox:CreateTexture(nil, "ARTWORK"))
    playIco:SetSize(11, 11)
    playIco:SetPoint("CENTER", 0, 0)
    ns.Media.SetIcon(playIco, "pause")
    playIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

    local sep = UI.VRule(d, 14)
    sep:SetPoint("LEFT", playBox, "RIGHT", 7, 0)

    local gph = UI.Text(d, 14, C.gold, "num")
    gph:SetPoint("LEFT", sep, "RIGHT", 8, 0)
    gph:SetText("124g/h")

    local total = UI.Text(d, 12, C.text2, "num")
    total:SetPoint("LEFT", gph, "RIGHT", 10, 0)
    total:SetText("48g")

    local rightIcons = { "close", "gear", "expand" }
    local prevR = nil
    for i = 1, #rightIcons do
        local t = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
        t:SetSize(12, 12)
        if prevR then
            t:SetPoint("RIGHT", prevR, "LEFT", -8, 0)
        else
            t:SetPoint("RIGHT", d, "TOPRIGHT", -12, r1Y)
        end
        ns.Media.SetIcon(t, rightIcons[i])
        t:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.85)
        prevR = t
    end

    -- Hairline between Row 1 and Row 2
    local mid = d:CreateTexture(nil, "ARTWORK")
    mid:SetPoint("TOPLEFT", d, "TOPLEFT", 10, -32)
    mid:SetPoint("TOPRIGHT", d, "TOPRIGHT", -10, -32)
    mid:SetHeight(1)
    UI.SetColor(mid, C.edge, 0.50)

    -- Row 2: dungeon icon + run timer + name | right: 5 instance pips + 3/5 + reset badge
    local r2Y = -45
    local runIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    runIco:SetSize(11, 11)
    runIco:SetPoint("LEFT", d, "TOPLEFT", 11, r2Y)
    ns.Media.SetIcon(runIco, "dungeon")
    runIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

    local runTime = UI.Text(d, 12, C.okText, "num")
    runTime:SetPoint("LEFT", runIco, "RIGHT", 6, 0)
    runTime:SetText("09:42")

    local runZone = UI.Text(d, 12, C.text3, "body")
    runZone:SetPoint("LEFT", runTime, "RIGHT", 8, 0)
    runZone:SetText("Stratholme")

    local resetBox = CreateFrame("Frame", nil, d)
    resetBox:SetSize(18, 18)
    resetBox:SetPoint("RIGHT", d, "TOPRIGHT", -10, r2Y)
    local resetBg = resetBox:CreateTexture(nil, "BACKGROUND")
    resetBg:SetAllPoints(resetBox)
    UI.SetColor(resetBg, { 0.20, 0.09, 0.12 }, 0.90)
    UI.Border(resetBox, C.emberSol, 0.75)
    local resetIco = UI.Unsnap(resetBox:CreateTexture(nil, "ARTWORK"))
    resetIco:SetSize(11, 11)
    resetIco:SetPoint("CENTER", 0, 0)
    ns.Media.SetIcon(resetIco, "reset")
    resetIco:SetVertexColor(C.emberRim[1], C.emberRim[2], C.emberRim[3], 1)

    local capTxt = UI.Text(d, 12, C.text2, "num")
    capTxt:SetPoint("RIGHT", resetBox, "LEFT", -8, 0)
    capTxt:SetText("3/5")

    local pipWrap = CreateFrame("Frame", nil, d)
    pipWrap:SetSize(48, 8)
    pipWrap:SetPoint("RIGHT", capTxt, "LEFT", -6, 0)
    for i = 1, 5 do
        local track = CreateFrame("Frame", nil, pipWrap)
        track:SetSize(8, 6)
        track:SetPoint("LEFT", (i - 1) * 10, 0)
        local tbg = track:CreateTexture(nil, "BACKGROUND")
        tbg:SetAllPoints(track)
        UI.SetColor(tbg, C.void, 0.95)
        UI.Border(track, C.edge2, 0.70)
        local fill = track:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", -1, 1)
        UI.SetColor(fill, i <= 3 and C.gold or C.stone2, i <= 3 and 1 or 0.55)
    end

    return d
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L

    local f = CreateFrame("Frame", "HIVEFarmTour", UIParent)
    f:SetSize(CARD_W, CARD_MIN_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    f:SetFrameStrata("DIALOG")
    -- Hide before hooking OnHide so initial build never sets tourSeen = true prematurely
    f:Hide()
    f:HookScript("OnHide", markSeen)

    UI.OuterKeyline(f, 0.88)
    UI.Slab(f, C.night, 0.98, C.edge)
    UI.AddSheen(f, 44)
    UI.MakeDraggable(f)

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
    icon:SetSize(26, 26)
    icon:SetPoint("LEFT", head, "LEFT", 14, 0)
    ns.Media.SetTex(icon, ns.Media.ICON)

    local wm = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    wm:SetSize(math.floor(15 * ns.Media.WORDMARK_RATIO), 15)
    wm:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    ns.Media.SetTex(wm, ns.Media.WORDMARK)
    wm:SetTexCoord(unpack(ns.Media.WORDMARK_COORDS))

    local sub = UI.Text(head, 12, C.text3, "caps")
    sub:SetPoint("LEFT", wm, "RIGHT", 7, 0)
    sub:SetText(L.ADDON_SUB)

    f.closeBtn = UI.IconButton(head, 24, "close", C.text3, C.emberRim, function()
        Tour.Dismiss(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", head, "RIGHT", -10, 0)

    -- Compact single-page body
    local contentW = CARD_W - PAD_X * 2

    f.heading = UI.Text(f, 15, C.text, "strong")
    f.heading:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X, -54)
    f.heading:SetWidth(contentW)
    f.heading:SetJustifyH("LEFT")

    f.lead = UI.Text(f, 12, C.text2, "body")
    if f.lead.SetJustifyV then f.lead:SetJustifyV("TOP") end
    f.lead:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X, -76)
    f.lead:SetWidth(contentW)
    f.lead:SetJustifyH("LEFT")
    f.lead:SetWordWrap(true)

    -- Visual mini-HUD example strip right inside the card
    f.demo = buildDemoStrip(f, contentW)

    -- 3 compact icon rows (the absolute essentials)
    f.rows = {}
    local textW = contentW - BADGE_SZ - 12
    for i = 1, #ROWS do
        local def = ROWS[i]
        local row = CreateFrame("Frame", nil, f)
        row:SetWidth(contentW)

        local badge = CreateFrame("Frame", nil, row)
        badge:SetSize(BADGE_SZ, BADGE_SZ)
        badge:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
        local bbg = badge:CreateTexture(nil, "BACKGROUND")
        bbg:SetAllPoints(badge)
        UI.SetColor(bbg, C.stone2, 0.85)
        UI.Border(badge, C.edge, 0.80)
        local bico = UI.Unsnap(badge:CreateTexture(nil, "ARTWORK"))
        bico:SetSize(13, 13)
        bico:SetPoint("CENTER", 0, 0)
        ns.Media.SetIcon(bico, def.icon)
        bico:SetVertexColor(def.tint[1], def.tint[2], def.tint[3], 1)

        row.badge = badge
        row.icon = bico

        row.key = UI.Text(row, 13, C.text, "strong")
        row.key:SetPoint("TOPLEFT", row, "TOPLEFT", BADGE_SZ + 12, 0)
        row.key:SetWidth(textW)
        row.key:SetJustifyH("LEFT")

        row.desc = UI.Text(row, 12, C.text2, "body")
        row.desc:SetPoint("TOPLEFT", row.key, "BOTTOMLEFT", 0, -2)
        row.desc:SetWidth(textW)
        row.desc:SetJustifyH("LEFT")
        if row.desc.SetJustifyV then row.desc:SetJustifyV("TOP") end
        row.desc:SetWordWrap(true)

        f.rows[i] = row
    end

    -- Clean footer (46px): /hf tour hint on left, Later + Show HUD on right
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

    f.hintFs = UI.Text(foot, 12, C.text3, "num")
    f.hintFs:SetPoint("LEFT", foot, "LEFT", 18, 0)
    f.hintFs:SetText(L.TOUR_REOPEN_HINT or "/hf tour")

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

function Tour.Show()
    pendingOnCombatEnd = false
    if not built then build() end
    if not frame then return end
    layoutCard()
    frame:Show()
end

function Tour.Hide()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        markSeen()
    end
end

function Tour.Dismiss(showHud)
    markSeen()
    if frame and frame:IsShown() then
        frame:Hide()
    end
    if showHud and ns.HUD and ns.HUD.SetShown then
        ns.HUD.SetShown(true)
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
