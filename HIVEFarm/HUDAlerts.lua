-- HUDAlerts.lua: single, non-interactive notification surface for loot, goals and instance slots,
-- plus the one question a player may have to answer after logging back in.
local _, ns = ...
local HUD, UI, C = ns.HUD, ns.UI, ns.UI.COLOR
local measureTextW = UI.TextWidth
local TOAST_W, TOAST_MAX = 354, 484
local toast, showNext

-- OnHide and OnStop can call each other. Release the current entry first.
local function finish(t, interrupted)
    if not t.since then return end
    t.since, t.current = nil, nil
    if t.anim and t.anim:IsPlaying() then t.anim:Stop() end
    if t:IsShown() then t:Hide() end
    if #t.queue == 0 then return end
    if interrupted and C_Timer and C_Timer.After then
        C_Timer.After(0.5, showNext)
    else
        showNext()
    end
end

local function buildDropToast()
    local t = CreateFrame("Frame", "HIVEFarmDropToast", UIParent)
    t._farmHudFont = true
    t.queue, t.quality = {}, {}
    t:SetSize(TOAST_W, 66)
    t:SetPoint("TOP", UIParent, "TOP", 0, -148)
    t:SetFrameStrata("HIGH")
    t:EnableMouse(false)
    t:Hide()

    t.keyline = UI.OuterKeyline(t, 0.85)
    t.bg = t:CreateTexture(nil, "BACKGROUND")
    t.bg:SetAllPoints(t)
    UI.SetColor(t.bg, C.void, 0.96)
    t.sheen = UI.Sheen(t, 62)
    t.border = UI.Border(t, C.edge2, 0.88)
    t.stateLine = UI.StateLine(t)
    t.stateLine:SetPoint("TOPLEFT", 1, 0)

    t.iconBox = CreateFrame("Frame", nil, t)
    t.iconBox:SetSize(46, 46)
    t.iconBox:SetPoint("LEFT", 10, 0)
    t.iconKeyline = t.iconBox:CreateTexture(nil, "BACKGROUND")
    t.iconKeyline:SetPoint("TOPLEFT", -1, 1)
    t.iconKeyline:SetPoint("BOTTOMRIGHT", 1, -1)
    t.iconKeyline:SetColorTexture(0, 0, 0, 1)
    t.glyphBg = t.iconBox:CreateTexture(nil, "BORDER", nil, 1)
    t.glyphBg:SetPoint("TOPLEFT", 1, -1)
    t.glyphBg:SetPoint("BOTTOMRIGHT", -1, 1)
    UI.SetColor(t.glyphBg, C.stone, 0.96)
    t.glyphBg:Hide()
    -- Separate Blizzard-icon vs addon-TRILINEAR texture objects so neither ever switches filter mode
    t.addonIcon = UI.Unsnap(t.iconBox:CreateTexture(nil, "ARTWORK"))
    t.addonIcon:SetSize(24, 24)
    t.addonIcon:SetPoint("CENTER", t.iconBox, "CENTER", 0, 0)
    t.addonIcon:Hide()
    t.itemIcon = UI.ItemIcon(t.iconBox, 44)
    t.itemIcon:SetPoint("CENTER", 0, 0)

    t.val = UI.Text(t, 23, C.gold, "num")
    t.val:SetWordWrap(false)

    t.name = UI.Text(t, 18, C.text, "strong")
    t.name:SetJustifyH("LEFT")
    t.name:SetWordWrap(false)
    t.detail = UI.Text(t, 12, C.text2, "body")
    t.detail:SetJustifyH("LEFT")
    t.detail:SetWordWrap(false)
    t.detail:SetPoint("LEFT", t.iconBox, "RIGHT", 14, -12)

    t.slotIcon = UI.Unsnap(t:CreateTexture(nil, "ARTWORK"))
    t.slotIcon:SetSize(16, 16)
    -- The arch has a solid sill below the centre of its texture.
    t.slotIcon:SetPoint("LEFT", t, "LEFT", 10, 1)
    ns.Media.SetIcon(t.slotIcon, "dungeon")
    UI.Tint(t.slotIcon, C.text2)
    t.arrow = UI.Unsnap(t:CreateTexture(nil, "ARTWORK"))
    t.arrow:SetSize(14, 14)
    ns.Media.SetIcon(t.arrow, "chevron-right")
    UI.Tint(t.arrow, C.text3)

    if t.CreateAnimationGroup then
        local ag = t:CreateAnimationGroup()
        local fadeIn = ag:CreateAnimation("Alpha")
        fadeIn:SetFromAlpha(0)
        fadeIn:SetToAlpha(1)
        fadeIn:SetDuration(0.12)
        fadeIn:SetOrder(1)

        local hold = ag:CreateAnimation("Alpha")
        hold:SetFromAlpha(1)
        hold:SetToAlpha(1)
        hold:SetOrder(2)

        local fadeOut = ag:CreateAnimation("Alpha")
        fadeOut:SetFromAlpha(1)
        fadeOut:SetToAlpha(0)
        fadeOut:SetDuration(0.32)
        fadeOut:SetOrder(3)

        ag:SetScript("OnFinished", function() finish(t, false) end)
        ag:SetScript("OnStop", function() finish(t, true) end)
        t.anim, t.hold = ag, hold
    end
    t:SetScript("OnHide", function() finish(t, true) end)
    return t
end

local function toastNow()
    if type(GetTime) == "function" then
        local ok, nowT = pcall(GetTime)
        if ok and ns.PlainNum(nowT) then return nowT end
    end
    return ns.Now()
end

local function dropDetail(entry)
    local L, src = ns.L, entry.source
    local detail, provider
    if src == "VND" then
        detail = L.RULE_MODE_VENDOR
    elseif src == "CUSTOM" then
        detail = L.RULE_MODE_CUSTOM
    elseif ns.PlainStr(src) then
        local base = src:match("^(.-)%-DE$")
        detail = base and L.DROP_MATERIALS or L.DROP_AUCTION
        provider = ns.LootTip.SourceNames()[base or src]
    end
    if ns.PlainNum(entry.qty) and entry.qty > 1 then
        local amount = "×" .. entry.qty
        detail = detail and (amount .. " · " .. detail) or amount
    end
    return detail, provider
end

local function layoutToast(t, color, detail, provider)
    local media = ns.Media
    local isGlyph = t.icon == t.addonIcon
    UI.Tint(t.stateLine, color)
    t.iconKeyline:Show()
    t.glyphBg:SetShown(isGlyph)
    t.itemIcon.keyline:Show()
    UI.SetColor(t.itemIcon.keyline, color, isGlyph and 0.45 or 0.97)
    -- Give long item names room before stepping the text down. The price
    -- always owns its column, even for an unusually large stack.
    local valueWidth = measureTextW(t.val, 72)
    if valueWidth > 164 then
        media.SetFont(t.val, 18, "num")
        valueWidth = math.min(200, measureTextW(t.val))
        t.val:SetWidth(valueWidth)
    end
    local used = 10 + 46 + 14 + 18 + valueWidth + 16
    local limit = TOAST_MAX - used
    local width = measureTextW(t.name, 168)
    if width > limit then
        media.SetFont(t.name, 15, "strong")
        width = measureTextW(t.name, 168)
    end
    t.name:ClearAllPoints()
    t.name:SetPoint("LEFT", t.iconBox, "RIGHT", 14, detail and 9 or 0)
    t.detail:SetShown(detail ~= nil)
    if detail then
        media.SetText(t.detail, provider and (detail .. " · " .. provider) or detail)
        if provider and measureTextW(t.detail) > limit then media.SetText(t.detail, detail) end
        width = math.max(width, measureTextW(t.detail))
    end
    local box = math.min(TOAST_MAX, math.max(TOAST_W, used + width + 8))
    t:SetWidth(box)
    t.name:SetWidth(box - used)
    t.detail:SetWidth(box - used)
end

local function paint(t, entry)
    local slot = entry.kind == "slot"
    t.keyline:SetShown(not slot)
    t.sheen:SetShown(not slot)
    t.border:SetShown(not slot)
    t.stateLine:SetShown(not slot)
    t.iconBox:SetShown(not slot)
    t.slotIcon:SetShown(slot)
    t.arrow:SetShown(slot)
    ns.Media.SetFont(t.name, slot and 16 or 18, slot and "num" or "strong")
    ns.Media.SetFont(t.val, slot and 16 or 23, "num")
    t.val:ClearAllPoints()
    t.val:SetWidth(0)
    if slot then
        t.icon = t.slotIcon
        t.detail:Hide()
        t.name:ClearAllPoints()
        t.name:SetWidth(0)
        ns.Media.SetText(t.name, entry.title)
        t.name:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        ns.Media.SetText(t.val, entry.rightText)
        t.val:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
        -- Equal columns keep the arrow centred even when the new count is 1/5.
        local column = math.max(measureTextW(t.name), measureTextW(t.val))
        local y = ns.isKorean and 1 or 0
        t:SetSize(35 + 2 * column + 26 + 10, 32)
        t.arrow:ClearAllPoints()
        t.arrow:SetPoint("CENTER", t, "LEFT", 35 + column + 13, 0)
        t.name:SetPoint("CENTER", t.arrow, "CENTER", -13 - column / 2, y)
        t.val:SetPoint("CENTER", t.arrow, "CENTER", 13 + column / 2, y)
        return
    end
    t.val:SetPoint("RIGHT", -16, 0)
    t:SetHeight(66)
    if entry.kind == "notice" then
        local ac = entry.accentColor or C.ok
        local tc = entry.titleColor or C.text
        if entry.glyph then
            ns.Media.SetIcon(t.addonIcon, entry.glyph)
            t.addonIcon:SetVertexColor(ac[1], ac[2], ac[3], 1)
            t.addonIcon:Show()
            t.itemIcon:Hide()
            t.icon = t.addonIcon
        else
            local nIcon = entry.icon or (ns.Media and ns.Media.ICON_MERCHANT) or 134400
            ns.Media.SetTex(t.itemIcon, nIcon)
            t.itemIcon:SetVertexColor(1, 1, 1, 1)
            t.itemIcon:Show()
            t.addonIcon:Hide()
            t.icon = t.itemIcon
        end
        ns.Media.SetText(t.name, entry.title or "")
        t.name:SetTextColor(tc[1], tc[2], tc[3], 1)
        ns.Media.SetText(t.val, entry.rightText or "")
        t.val:SetTextColor(ac[1], ac[2], ac[3], 1)
        layoutToast(t, ac)
    else
        local qr, qg, qb = UI.QualityTextColor(entry.quality)
        local rr, rg, rb = UI.QualityColor(entry.quality)
        ns.Media.SetTex(t.itemIcon, entry.icon or 134400)
        t.itemIcon:SetVertexColor(1, 1, 1, 1)
        t.itemIcon:Show()
        t.addonIcon:Hide()
        t.icon = t.itemIcon
        t.quality[1], t.quality[2], t.quality[3] = rr, rg, rb
        ns.Media.SetText(t.name, entry.name or "Item")
        t.name:SetTextColor(qr, qg, qb, 1)
        ns.Media.SetText(t.val, ns.FormatGold(entry.totalValue or 0, true))
        local vc = UI.MoneyColor(entry.totalValue or 0, true)
        t.val:SetTextColor(vc[1], vc[2], vc[3], 1)
        layoutToast(t, t.quality, dropDetail(entry))
    end
end

showNext = function()
    local t = toast
    if #t.queue == 0 then return end
    local now = toastNow()
    if t.since then
        -- Recover on the next arrival if the client lost an animation callback.
        if t:IsShown() and (not t.anim or t.anim:IsPlaying()) and now - t.since < 6 then return end
        t.since = nil
        if t.anim then t.anim:Stop() end
    end
    local entry = table.remove(t.queue, 1)
    paint(t, entry)
    t.since, t.current = now, entry
    t:SetAlpha(1)
    t:Show()
    local slot = entry.kind == "slot"
    if not slot then UI.ReflectOnce(t.stateLine) end
    if t.anim then
        t.hold:SetDuration(slot and 1.56 or 3.8)
        t.anim:Play()
    elseif C_Timer and C_Timer.After then
        -- Timestamps can match for two shows in a single frame.
        local ticket = (t.ticket or 0) + 1
        t.ticket = ticket
        C_Timer.After(slot and 2 or 4.2, function()
            if ticket == t.ticket then finish(t, false) end
        end)
    end
    if slot then
        if type(PlaySoundFile) == "function" then pcall(PlaySoundFile, ns.Media.SLOT_SOUND, "SFX") end
    elseif entry.sound ~= false and type(PlaySound) == "function" then
        local sid = (type(entry.sound) == "number" and entry.sound)
            or (type(SOUNDKIT) == "table" and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 8959
        pcall(PlaySound, sid)
    end
end

local function enqueue(entry)
    if not toast then toast = buildDropToast() end
    local queue = toast.queue
    if #queue >= 5 then table.remove(queue, 1) end
    queue[#queue + 1] = entry
    showNext()
end

function HUD.ShowDropAlert(drop)
    if type(drop) == "table" then enqueue(drop) end
end

function HUD.ShowNoticeToast(opts)
    if type(opts) ~= "table" then return end
    enqueue({
        kind = "notice",
        title = opts.title,
        rightText = opts.rightText,
        accentColor = opts.accentColor,
        titleColor = opts.titleColor,
        icon = opts.icon,
        glyph = opts.glyph,
        sound = opts.sound,
    })
end

function HUD.View.checkGoldGoalAlert(stats)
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
    if s.goalAlerted then return end
    -- A hidden HUD still announces goals. Net already includes only the
    -- deductions that the player enabled.
    local current = stats and stats.net or select(6, ns.Tracker.GetLiveRates())
    local goalCopper = goalGold * 10000
    if current >= goalCopper then
        s.goalAlerted = true
        s.goalAlertedGold = goalGold
        HUD.ShowNoticeToast({
            title = ns.L.NOTICE_GOLD_GOAL,
            rightText = ns.FormatGoal(goalGold),
            accentColor = C.ok,
            titleColor = C.text,
            icon = ns.Media.ICON_MERCHANT,
        })
    end
end

local ask

-- Sits right below the toast. It stays until answered or until the player
-- leaves the dungeon, and never blocks combat.
local function buildAsk()
    local f = CreateFrame("Frame", "HIVEFarmLateReset", UIParent)
    f:SetPoint("TOP", UIParent, "TOP", 0, -226)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    f:Hide()
    f.keyline = UI.OuterKeyline(f, 0.85)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    UI.SetColor(f.bg, C.void, 0.96)
    f.sheen = UI.Sheen(f, 62)
    f.border = UI.Border(f, C.edge2, 0.88)
    f.stateLine = UI.StateLine(f)
    f.stateLine:SetPoint("TOPLEFT", 1, 0)
    UI.Tint(f.stateLine, C.amber)
    f.title = UI.Text(f, 15, C.text, "strong")
    f.title:SetPoint("TOPLEFT", 16, -14)
    f.title:SetWordWrap(false)
    f.tip = UI.Text(f, 12, C.text2, "body")
    f.tip:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
    f.tip:SetWordWrap(false)
    f.fresh = UI.Button(f, 10, 28, "", "go", function() ns.Lockouts.AnswerLateReset(true) end)
    f.fresh:SetPoint("BOTTOMLEFT", 16, 14)
    f.keep = UI.Button(f, 10, 28, "", "stone", function() ns.Lockouts.AnswerLateReset(false) end)
    f.keep:SetPoint("LEFT", f.fresh, "RIGHT", 8, 0)
    return f
end

local function refreshAsk()
    if not ns.Lockouts.LateReset() then
        if ask then ask:Hide() end
        return
    end
    ask = ask or buildAsk()
    local L, text = ns.L, ns.Media.SetText
    text(ask.title, L.LATE_RESET_ASK)
    text(ask.tip, L.LATE_RESET_TIP)
    text(ask.fresh.label, L.LATE_RESET_NEW)
    text(ask.keep.label, L.LATE_RESET_KEEP)
    local button = math.max(measureTextW(ask.fresh.label, 130), measureTextW(ask.keep.label, 130)) + 28
    local width = math.max(TOAST_W - 32, measureTextW(ask.title, 300), measureTextW(ask.tip, 320), 2 * button + 8)
    button = math.floor((width - 8) / 2)
    ask.fresh:SetWidth(button)
    ask.keep:SetWidth(button)
    ask:SetSize(2 * button + 40, 110)
    ask:Show()
end

ns.On("FONTS_CHANGED", function()
    if toast and toast.current then paint(toast, toast.current) end
    refreshAsk()
end)
ns.On("LOGIN_UI", refreshAsk)
ns.On("LOCKOUTS_CHANGED", refreshAsk)
ns.On("LATE_RESET", function(count)
    refreshAsk()
    HUD.ShowNoticeToast({
        title = ns.L.NOTICE_LATE_RESET,
        rightText = ("%d/%d"):format(count, HUD.View.CAP),
        accentColor = C.ok,
        glyph = "dungeon",
    })
end)
ns.On("BIG_DROP", HUD.ShowDropAlert)
ns.On("LOCKOUT_SLOT_FREED", function(count, cap)
    cap = cap or HUD.View.CAP
    enqueue({
        kind = "slot",
        title = ("%d/%d"):format(cap, cap),
        rightText = ("%d/%d"):format(count or 0, cap),
    })
end)
