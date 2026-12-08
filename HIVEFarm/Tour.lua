-- Tour.lua: Minimalist 3-step first-launch tour for HIVE Farm (WoW Forever 16001).
-- Builds lazily on first Show(); zero frames at load time, zero OnUpdate, combat-safe login deferral.
local _, ns = ...

local Tour = {}
ns.Tour = Tour

local UI = ns.UI
local C = UI.COLOR

local TOTAL_STEPS = 3
local CARD_W = 460
local CARD_H = 322

local frame
local built = false
local currentStep = 1
local pendingOnCombatEnd = false

local DOT_COLORS = { C.gold, C.ember, C.ok }

local STEP_KEYS = {
    {
        title = "TOUR_S1_TITLE",
        lead = "TOUR_S1_LEAD",
        bullets = {
            { "TOUR_S1_B1_KEY", "TOUR_S1_B1_TXT" },
            { "TOUR_S1_B2_KEY", "TOUR_S1_B2_TXT" },
            { "TOUR_S1_B3_KEY", "TOUR_S1_B3_TXT" },
        },
    },
    {
        title = "TOUR_S2_TITLE",
        lead = "TOUR_S2_LEAD",
        bullets = {
            { "TOUR_S2_B1_KEY", "TOUR_S2_B1_TXT" },
            { "TOUR_S2_B2_KEY", "TOUR_S2_B2_TXT" },
            { "TOUR_S2_B3_KEY", "TOUR_S2_B3_TXT" },
        },
    },
    {
        title = "TOUR_S3_TITLE",
        lead = "TOUR_S3_LEAD",
        bullets = {
            { "TOUR_S3_B1_KEY", "TOUR_S3_B1_TXT" },
            { "TOUR_S3_B2_KEY", "TOUR_S3_B2_TXT" },
            { "TOUR_S3_B3_KEY", "TOUR_S3_B3_TXT" },
        },
    },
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

local function renderStep(step)
    if not frame then return end
    local L = ns.L
    local idx = math.max(1, math.min(TOTAL_STEPS, tonumber(step) or 1))
    currentStep = idx

    local def = STEP_KEYS[idx]
    frame.stepFs:SetText(L.TOUR_STEP_FMT:format(idx, TOTAL_STEPS))
    frame.heading:SetText(L[def.title] or "")
    frame.lead:SetText(L[def.lead] or "")

    -- Grow the card with its (wrapped) content so the footer never covers text
    -- Wrapped height: trust GetStringHeight, but never below lines estimated from the unbounded width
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
    local contentH = 84 + textH(frame.lead, 17)
    for i = 1, 3 do
        local row = frame.bullets[i]
        local b = def.bullets[i]
        if b then
            row:Show()
            row.key:SetText(L[b[1]] or "")
            row.desc:SetText(L[b[2]] or "")
            contentH = contentH + (i == 1 and 14 or 10) + textH(row.key, 16) + 3 + textH(row.desc, 15)
        else
            row:Hide()
        end
    end
    frame:SetHeight(math.max(CARD_H, contentH + 24 + 48))

    for i = 1, TOTAL_STEPS do
        local pill = frame.pills[i]
        if i == idx then
            UI.SetColor(pill, C.ember, 1)
        elseif i < idx then
            UI.SetColor(pill, C.gold, 0.95)
        else
            UI.SetColor(pill, C.edge2, 0.80)
        end
    end

    local isFirst = (idx == 1)
    local isLast = (idx == TOTAL_STEPS)
    frame.skipBtn:SetShown(not isLast)
    frame.backBtn:SetShown(not isFirst and not isLast)
    frame.nextBtn:SetShown(not isLast)
    frame.laterBtn:SetShown(isLast)
    frame.showHudBtn:SetShown(isLast)
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L

    local f = CreateFrame("Frame", "HIVEFarmTour", UIParent)
    f:SetSize(CARD_W, CARD_H)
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

    f.stepFs = UI.Text(head, 12, C.text3, "num")
    f.stepFs:SetPoint("RIGHT", f.closeBtn, "LEFT", -8, 0)

    -- Open, airy body (no nested boxes)
    local padX = 22
    local contentW = CARD_W - padX * 2

    f.heading = UI.Text(f, 16, C.text, "strong")
    f.heading:SetPoint("TOPLEFT", f, "TOPLEFT", padX, -59)
    f.heading:SetWidth(contentW)
    f.heading:SetJustifyH("LEFT")

    f.lead = UI.Text(f, 13, C.text2, "body")
    if f.lead.SetJustifyV then f.lead:SetJustifyV("TOP") end
    f.lead:SetPoint("TOPLEFT", f, "TOPLEFT", padX, -84)
    f.lead:SetWidth(contentW)
    f.lead:SetJustifyH("LEFT")
    f.lead:SetWordWrap(true)

    -- Bullets flow below the (possibly 2-line) lead and below each other's wrapped text,
    -- so longer translations never overlap.
    f.bullets = {}
    local prevAnchor = f.lead
    for i = 1, 3 do
        local row = CreateFrame("Frame", nil, f)
        row:SetSize(contentW, 16)
        -- desc sits 16px right of its row, so step back to keep all bullets on one left edge
        row:SetPoint("TOPLEFT", prevAnchor, "BOTTOMLEFT", i == 1 and 0 or -16, i == 1 and -14 or -10)

        local dot = row:CreateTexture(nil, "ARTWORK")
        dot:SetSize(6, 6)
        dot:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -5)
        UI.SetColor(dot, DOT_COLORS[i] or C.gold, 1)

        row.key = UI.Text(row, 13, C.text, "strong")
        row.key:SetPoint("TOPLEFT", row, "TOPLEFT", 16, 0)
        row.key:SetWidth(contentW - 16)
        row.key:SetJustifyH("LEFT")

        row.desc = UI.Text(row, 12, C.text2, "body")
        row.desc:SetPoint("TOPLEFT", row.key, "BOTTOMLEFT", 0, -3)
        row.desc:SetWidth(contentW - 16)
        row.desc:SetJustifyH("LEFT")
        if row.desc.SetJustifyV then row.desc:SetJustifyV("TOP") end
        row.desc:SetWordWrap(true)

        f.bullets[i] = row
        prevAnchor = row.desc
    end

    -- Calm footer (48px)
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(48)

    local footBg = foot:CreateTexture(nil, "BACKGROUND")
    footBg:SetAllPoints(foot)
    UI.SetColor(footBg, C.void, 0.80)

    local footRule = foot:CreateTexture(nil, "ARTWORK")
    footRule:SetPoint("TOPLEFT", 16, 0)
    footRule:SetPoint("TOPRIGHT", -16, 0)
    footRule:SetHeight(1)
    UI.SetColor(footRule, C.edge, 0.50)

    f.pills = {}
    for i = 1, TOTAL_STEPS do
        local pill = foot:CreateTexture(nil, "ARTWORK")
        pill:SetSize(22, 4)
        pill:SetPoint("LEFT", foot, "LEFT", 18 + (i - 1) * 28, 0)
        UI.SetColor(pill, C.edge2, 0.80)
        f.pills[i] = pill
    end

    -- Subtle borderless Skip button next to pills (steps 1-2)
    local skip = CreateFrame("Button", nil, foot)
    skip:SetSize(92, 24)
    skip:SetPoint("LEFT", foot, "LEFT", 110, 0)
    skip.fs = UI.Text(skip, 12, C.text3, "body")
    skip.fs:SetPoint("LEFT", 2, 0)
    skip.fs:SetText(L.TOUR_SKIP)
    skip:SetScript("OnEnter", function(self)
        self.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
    end)
    skip:SetScript("OnLeave", function(self)
        self.fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end)
    skip:SetScript("OnClick", function()
        Tour.Dismiss(false)
    end)
    f.skipBtn = skip

    -- Right navigation actions
    f.nextBtn = UI.Button(foot, 92, 28, L.TOUR_NEXT, "ember", function()
        Tour.Next()
    end)
    f.nextBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)

    f.backBtn = UI.Button(foot, 80, 28, L.TOUR_BACK, "ghost", function()
        Tour.Prev()
    end)
    f.backBtn:SetPoint("RIGHT", f.nextBtn, "LEFT", -8, 0)

    f.showHudBtn = UI.Button(foot, 142, 28, L.TOUR_SHOW_HUD, "emerald", function()
        Tour.Dismiss(true)
    end)
    f.showHudBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)

    f.laterBtn = UI.Button(foot, 76, 28, L.TOUR_LATER, "ghost", function()
        Tour.Dismiss(false)
    end)
    f.laterBtn:SetPoint("RIGHT", f.showHudBtn, "LEFT", -8, 0)

    frame = f
    built = true
end

function Tour.Show(step)
    pendingOnCombatEnd = false
    if not built then build() end
    if not frame then return end
    renderStep(step or 1)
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

function Tour.Next()
    if currentStep < TOTAL_STEPS then
        renderStep(currentStep + 1)
    end
end

function Tour.Prev()
    if currentStep > 1 then
        renderStep(currentStep - 1)
    end
end

function Tour.GetStep()
    return currentStep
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
    Tour.Show(1)
    return true
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if pendingOnCombatEnd then
            pendingOnCombatEnd = false
            if ns.db and not ns.db.tourSeen then
                Tour.Show(1)
            end
        end
    end)
    Tour.MaybeShowOnLogin()
end)
