-- UI.lua: HIVE obsidian/gunmetal/ember/gold design primitives and clean reusable widgets.
-- Registers zero events and creates zero frames at load time.
local _, ns = ...

local UI = {}
ns.UI = UI

local COLOR = {
    void     = { 0.043, 0.051, 0.067 }, -- #0b0d11
    night    = { 0.055, 0.067, 0.086 }, -- #0e1116
    stone    = { 0.071, 0.086, 0.110 }, -- #12161c
    stone2   = { 0.098, 0.118, 0.153 }, -- #191e27
    stone3   = { 0.133, 0.157, 0.200 }, -- #222833
    edge     = { 0.153, 0.180, 0.224 }, -- #272e39
    edge2    = { 0.212, 0.251, 0.302 }, -- #36404d
    selected = { 0.259, 0.310, 0.380 }, -- #424f61
    text     = { 0.933, 0.941, 0.953 }, -- #eef0f3
    text2    = { 0.796, 0.824, 0.867 }, -- #cbd2dd (crisp readability on obsidian)
    text3    = { 0.686, 0.725, 0.784 }, -- #afb9c8 (lifted for clean 12px legibility)
    textDim  = { 0.459, 0.494, 0.553 }, -- #757e8d (~4.4:1 disabled contrast on obsidian)
    ember    = { 0.941, 0.176, 0.294 }, -- #f02d4b (2px signature accents & borders)
    emberSol = { 0.784, 0.102, 0.224 }, -- #c81a39 (5.74:1 with white)
    emberHover = { 0.855, 0.125, 0.247 }, -- #da203f (4.85:1 AA with white)
    emberRim = { 1.000, 0.420, 0.478 }, -- #ff6b7a
    emberBg  = { 0.188, 0.090, 0.122 }, -- #30171f
    emberBgHover = { 0.243, 0.114, 0.153 }, -- #3e1d27
    gold     = { 1.000, 0.812, 0.329 }, -- #ffcf54
    goldCoin = { 0.914, 0.725, 0.286 }, -- #e9b949
    silver   = { 0.706, 0.749, 0.800 }, -- #b4bfcc (cool sterling silver for 1s-99s, clearly distinct from #eef0f3 white)
    copper   = { 0.855, 0.569, 0.369 }, -- #da915e (warm readable copper for 1c-99c)
    ok       = { 0.227, 0.816, 0.471 }, -- #3ad078
    okText   = { 0.620, 0.945, 0.755 }, -- #9ef1c1
    okBg     = { 0.090, 0.239, 0.161 }, -- #173d29
    amber    = { 0.961, 0.620, 0.141 }, -- #f59e24
    amberBg  = { 0.141, 0.102, 0.051 }, -- #241a0d
    sky      = { 0.302, 0.639, 1.000 }, -- #4da3ff
    skyBg    = { 0.071, 0.129, 0.188 }, -- #122130
    arcane   = { 0.800, 0.580, 1.000 }, -- #cc94ff
    arcaneBg = { 0.110, 0.078, 0.165 }, -- #1c142a
    arcaneEdge = { 0.639, 0.361, 0.922 }, -- #a35ceb
    itemEdge = { 0.459, 0.376, 0.267 }, -- #756044
    white    = { 1.000, 1.000, 1.000 },
}
UI.COLOR = COLOR

UI.QUALITY = {
    [0] = { 0.616, 0.616, 0.616 },
    [1] = { 1.000, 1.000, 1.000 },
    [2] = { 0.118, 1.000, 0.000 },
    [3] = { 0.000, 0.439, 0.867 },
    [4] = { 0.639, 0.208, 0.933 },
    [5] = { 1.000, 0.502, 0.000 },
}

local qualColorFn, qualColorCache = nil, {}

function UI.QualityColor(q)
    local fn = C_Item and C_Item.GetItemQualityColor
    if fn and type(q) == "number" then
        if qualColorFn ~= fn then
            qualColorFn = fn
            for k in pairs(qualColorCache) do qualColorCache[k] = nil end
        end
        local cached = qualColorCache[q]
        if cached then return cached[1], cached[2], cached[3] end
        local ok, r, g, b = pcall(fn, q)
        if ok and ns.PlainNum(r) and ns.PlainNum(g) and ns.PlainNum(b) then
            qualColorCache[q] = { r, g, b }
            return r, g, b
        end
    end
    local c = UI.QUALITY[q or 1] or COLOR.text
    return c[1], c[2], c[3]
end

-- Item names as body text: WoW's blue/purple sit near 3.6:1 on obsidian; lift them toward
-- >= 4.5:1 while keeping the hue players read instantly.
local QUALITY_TEXT = {
    [3] = { 0.235, 0.588, 1.000 }, -- #3c96ff
    [4] = { 0.741, 0.455, 1.000 }, -- #bd74ff
}
function UI.QualityTextColor(q)
    local c = QUALITY_TEXT[q]
    if c then return c[1], c[2], c[3] end
    return UI.QualityColor(q)
end


-- Authentic WoW currency hierarchy: >= 1g Gold, 1s..99s Silver, 1c..99c Copper, 0 muted.
-- Fast variant for already-validated internal numbers (zero pcall overhead in UI hotpaths).
function UI.MoneyColorNum(copper, isHero)
    if copper < 0 then return COLOR.emberRim end
    if copper < 100 then
        return (copper > 0) and COLOR.copper or COLOR.text3
    elseif copper < 10000 then
        return COLOR.silver
    end
    return isHero and COLOR.gold or COLOR.goldCoin
end

function UI.MoneyColor(copper, isHero)
    if not ns.PlainNum(copper) then return COLOR.text3 end
    return UI.MoneyColorNum(copper, isHero)
end

-- One description of a saved rule for the list, item details and loot.
function UI.RuleLabel(mode, sell, copper)
    local L, C = ns.L, COLOR
    if mode == "market" then
        return L.SRC_CHIP_MARKET, L.RULE_MODE_MARKET, C.sky
    elseif mode == "vendor" and sell then
        return L.SRC_CHIP_RULE, L.LOOT_RULE_PRICE, C.amber
    elseif mode == "vendor" then
        return L.SRC_CHIP_VND, L.RULE_MODE_VENDOR, C.gold
    elseif mode == "custom" then
        if (copper or 0) <= 0 then
            return L.SRC_CHIP_IGNORED, L.RULE_MODE_IGNORE, C.textDim
        end
        return L.SRC_CHIP_CUSTOM, L.RULE_MODE_CUSTOM, C.sky
    end
end

-- The notification, percentage and last pixel of a bar all mean the
-- same thing: the full amount was earned, down to the last copper.
function UI.GoalPercent(earned, target, showExcess)
    if earned <= 0 or target <= 0 then return 0 end
    if earned >= target and not showExcess then return 100 end
    local rounded = math.floor(earned * 100 / target + 0.5)
    return earned < target and math.min(99, rounded) or rounded
end

function UI.PaintGoal(fill, width, earned, target)
    if earned <= 0 or target <= 0 then fill:Hide(); return end
    local reached = earned >= target
    local amount = reached and width or math.min(width - 1, math.floor(width * earned / target + 0.5))
    if amount <= 0 then fill:Hide(); return end
    if fill.pixels ~= amount then
        fill.pixels = amount
        fill:SetWidth(amount)
    end
    if fill.reached ~= reached then
        fill.reached = reached
        UI.SetColor(fill, reached and COLOR.ok or COLOR.gold, 0.95)
    end
    if not fill:IsShown() then fill:Show() end
end

-- Exact equivalence key for ns.FormatGPH(copper) + UI.MoneyColorNum(copper):
-- if two numbers share the same key, both formatted GPH string and money color are identical.
function UI.GphDisplayKey(copper)
    if type(copper) ~= "number" then return nil end
    if copper == 0 then return 0 end
    local absC = copper < 0 and -copper or copper
    local sign = copper < 0 and -1 or 1
    if absC >= 100000 then
        -- Offset by 1e6 so >=10g ("10g") never collides with <10g rounded to 10g ("10g 00s").
        return sign * (math.floor(absC / 10000 + 0.5) + 1000000)
    end
    local c = math.floor(absC + 0.5)
    if c == 0 then return sign * 0.5 end
    local g = math.floor(c / 10000)
    if g > 0 then
        return sign * (g * 10000 + math.floor((c % 10000) / 100) * 100)
    end
    local s = math.floor(c / 100)
    if s > 0 then return sign * (s * 100) end
    return sign * c
end

-- 1-slot shared caches so HUD, Window StatusPill and Session/Stats share identical formatted strings per tick.
local lastDurSec, lastDurHours, lastDurStr = nil, nil, nil
-- Why the clock stands still. Without a reason the player paused it.
function UI.PauseLabel(reason)
    local L = ns.L
    return reason == "afk" and L.PAUSED_AFK or reason == "resting" and L.PAUSED_CITY
        or reason == "outside" and L.PAUSED_OUTSIDE or reason == "loot" and L.PAUSED_LOOT or L.PAUSED
end

function UI.TickDuration(seconds, showHours)
    local h = showHours and true or false
    if seconds == lastDurSec and h == lastDurHours then return lastDurStr end
    local str = ns.FormatDuration(seconds, h)
    lastDurSec, lastDurHours, lastDurStr = seconds, h, str
    return str
end

local lastGphKey, lastGphStr = nil, nil
function UI.TickGPH(copper, key)
    local k = key ~= nil and key or UI.GphDisplayKey(copper)
    if k ~= nil and k == lastGphKey then return lastGphStr end
    local str = ns.FormatGPH(copper)
    lastGphKey, lastGphStr = k, str
    return str
end

function UI.Hex(c)
    return ("%02x%02x%02x"):format(
        math.floor(c[1] * 255 + 0.5),
        math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5)
    )
end

function UI.Pixel(frame)
    local eff = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
    local phys
    if type(GetPhysicalScreenSize) == "function" then
        local _, h = GetPhysicalScreenSize()
        phys = h
    end
    if ns.PlainNum(eff) and eff > 0 and ns.PlainNum(phys) and phys > 0 then
        local px = 768 / phys / eff
        if px >= 0.2 and px <= 4 then return px end
    end
    return 1
end

function UI.SetColor(tex, c, alpha)
    tex:SetColorTexture(c[1], c[2], c[3], alpha ~= nil and alpha or (c[4] or 1))
end

-- For layout-owned regions only. Route every visibility change here so
-- repeated drops can skip the client call without querying the frame.
function UI.ShowWhen(region, show)
    local shown = not not show
    if region._farmShown == shown then return end
    region._farmShown = shown
    region:SetShown(shown)
end

function UI.Unsnap(tex)
    if not tex then return tex end
    if tex.SetSnapToPixelGrid then pcall(tex.SetSnapToPixelGrid, tex, false) end
    if tex.SetTexelSnappingBias then pcall(tex.SetTexelSnappingBias, tex, 0) end
    return tex
end

function UI.Text(parent, size, color, style, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    ns.Media.SetFont(fs, math.max(12, size or 13), style, flags)
    local c = color or COLOR.text
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
    -- Crisp zero-shadow text on obsidian surfaces (matches HIVE Guild Tools)
    fs:SetShadowOffset(0, 0)
    return fs
end

-- A constrained font string can already be wrapping or clipped. Use the
-- width of its full text and leave space while the client's font loads.
function UI.TextWidth(fs, fallback)
    local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
    local width = measure and measure(fs)
    if ns.PlainNum(width) and width > 0 then return math.ceil(width) end
    local text = fs:GetText()
    return math.max(fallback or 20, ns.PlainStr(text) and #text * 7 or 0)
end

-- Prompts and small instructions have to hold up over a translucent HUD.
-- Round only their own layout, never a parent or a secure overlay.
function UI.Hint(parent, size, color)
    local fs = UI.Text(parent, size or 13, color or COLOR.text3, "strong")
    fs:SetRoundLayoutToNearestPixel(true)
    return fs
end

function UI.SetFloatingShadow(fs, floating)
    if floating then
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 1)
    else
        fs:SetShadowOffset(0, 0)
    end
end

-- Follow the silhouette, without putting a plate behind floating controls.
function UI.FloatingShade(owner, icon, visible, shape)
    local shade = icon._farmShade
    if not shade and visible then
        shade = UI.Unsnap(owner:CreateTexture(nil, "BORDER"))
        shade:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2)
        shade:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
        ns.Media.SetTex(shade, ns.Media.CONTOUR)
        ns.Media.SetContour(shade, shape or icon._farmGlyph)
        shade:SetVertexColor(0, 0, 0, 0.88)
        icon._farmShade = shade
    elseif shade and shade:IsShown() ~= visible then
        shade:SetShown(visible)
    end
end

function UI.SetFloatingLegibility(fs, floating, size, style)
    if not fs then return end
    if floating then
        -- Promote light body copy to Inter-SemiBold and keep small (<20px) text outline-free
        -- with a crisp full-opacity drop shadow so letters stay open and effortless to read over 3D terrain.
        local floatStyle = (style == "body") and "strong" or (style or "strong")
        local sz = math.max(12, size or 13)
        local flags = (sz >= 20) and "OUTLINE" or ""
        ns.Media.SetFont(fs, sz, floatStyle, flags)
    else
        ns.Media.SetFont(fs, math.max(12, size or 13), style, "")
    end
    UI.SetFloatingShadow(fs, floating)
end

-- Item icon with Blizzard's baked-in bevel trimmed off and a crisp 1px black keyline behind it.
function UI.ItemIcon(parent, size)
    local t = UI.Unsnap(parent:CreateTexture(nil, "ARTWORK"))
    t:SetSize(size, size)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local k = parent:CreateTexture(nil, "BORDER")
    k:SetPoint("TOPLEFT", t, "TOPLEFT", -1, 1)
    k:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 1, -1)
    k:SetColorTexture(0, 0, 0, 0.9)
    t.keyline = k
    return t
end

function UI.VRule(parent, height)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetSize(1, height or 16)
    UI.SetColor(t, COLOR.edge, 0.55)
    return t
end

-- Crisp 1px outer black keyline around obsidian cards for high contrast against any game backdrop
function UI.OuterKeyline(parent, alpha)
    local px = UI.Pixel(parent)
    local a = alpha or 0.85
    local k = {}
    local function edge()
        local t = parent:CreateTexture(nil, "BACKGROUND", nil, -2)
        t:SetColorTexture(0, 0, 0, a)
        return t
    end
    k.top = edge()
    k.top:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", -px, 0)
    k.top:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", px, 0)
    k.top:SetHeight(px)

    k.bottom = edge()
    k.bottom:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", -px, 0)
    k.bottom:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", px, 0)
    k.bottom:SetHeight(px)

    k.left = edge()
    k.left:SetPoint("TOPRIGHT", parent, "TOPLEFT", 0, 0)
    k.left:SetPoint("BOTTOMRIGHT", parent, "BOTTOMLEFT", 0, 0)
    k.left:SetWidth(px)

    k.right = edge()
    k.right:SetPoint("TOPLEFT", parent, "TOPRIGHT", 0, 0)
    k.right:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", 0, 0)
    k.right:SetWidth(px)

    k._shown = true
    function k:SetShown(shown)
        local v = shown and true or false
        if self._shown == v then return end
        self._shown = v
        self.top:SetShown(v)
        self.bottom:SetShown(v)
        self.left:SetShown(v)
        self.right:SetShown(v)
    end
    return k
end

-- The same button can represent a different record after a scroll, a
-- price update or an addon load. Do not retain the old record on press.
function UI.RebindRow(scope)
    scope._binding = (scope._binding or 0) + 1
end

local function pressRow(btn)
    btn._pressedBinding = btn._clickScope._binding or 0
end

local function cancelRowPress(btn)
    if btn._pressedBinding ~= nil then btn._pressedBinding = false end
end

local function releaseRow(btn, mouse)
    local pressed = btn._pressedBinding
    btn._pressedBinding = nil
    if pressed ~= nil and pressed ~= (btn._clickScope._binding or 0) then return end
    if btn:IsVisible() then btn._rowAction(btn, mouse) end
end

function UI.RowClick(btn, scope, action)
    if not scope then btn:SetScript("OnClick", action); return end
    btn._clickScope, btn._rowAction = scope, action
    btn:SetScript("OnMouseDown", pressRow)
    btn:HookScript("OnHide", cancelRowPress)
    btn:SetScript("OnClick", releaseRow)
end

function UI.IconButton(parent, size, iconName, tint, hoverTint, onClick, ghost, scope)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    if not ghost then b.border = UI.Border(b, COLOR.edge, 0.75) end

    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    local icoSz = ghost and (size >= 22 and 16 or 14) or math.max(12, math.floor(size * 0.28 + 0.5) * 2)
    b.ico:SetSize(icoSz, icoSz)
    b.ico:SetPoint("CENTER", 0, 0)
    ns.Media.SetIcon(b.ico, iconName)

    b._iconName = iconName
    b._ghost = ghost and true or false
    b._tint = tint or COLOR.text2
    b._hoverTint = hoverTint or COLOR.white
    b._borderCol = COLOR.edge
    b._borderAlpha = ghost and 0 or 0.75
    b._hoverBorder = COLOR.edge2
    b._hoverBorderAlpha = ghost and 0 or 0.95
    b._bgCol = COLOR.stone2
    b._bgAlpha = ghost and 0 or 0.78
    b._hoverBgCol = COLOR.stone3
    b._hoverBgAlpha = ghost and 0.75 or 0.96
    b._disabled = false
    b._frameless = false
    b._hovered = false

    local function paint(hover)
        local fl = b._frameless
        if b._disabled then
            UI.SetColor(b.bg, COLOR.stone, (b._ghost or fl) and 0 or 0.85)
            if b.border then b.border:SetColor(COLOR.edge, fl and 0 or 0.70) end
            local dc = fl and COLOR.text2 or COLOR.textDim
            b.ico:SetVertexColor(dc[1], dc[2], dc[3], fl and 0.88 or 0.90)
        elseif fl then
            UI.SetColor(b.bg, b._bgCol, 0)
            if b.border then b.border:SetColor(b._borderCol, 0) end
            local tc = hover and b._hoverTint or b._tint
            b.ico:SetVertexColor(tc[1], tc[2], tc[3], 1)
        else
            UI.SetColor(b.bg, hover and b._hoverBgCol or b._bgCol, hover and b._hoverBgAlpha or b._bgAlpha)
            if b.border then
                b.border:SetColor(hover and b._hoverBorder or b._borderCol, hover and b._hoverBorderAlpha or b._borderAlpha)
            end
            local tc = hover and b._hoverTint or b._tint
            b.ico:SetVertexColor(tc[1], tc[2], tc[3], 1)
        end
    end
    paint(false)

    function b:SetIcon(name)
        if self._iconName == name then return end
        self._iconName = name
        ns.Media.SetIcon(self.ico, name)
    end
    function b:SetFrameless(fl)
        local nf = fl and true or false
        if self._frameless ~= nf then
            self._frameless = nf
            UI.FloatingShade(self, self.ico, nf)
            paint(self._hovered)
        end
    end
    function b:SetPalette(bgCol, bgAlpha, borderCol, hoverBorder, icoCol, hoverIco, borderAlpha)
        local nBg = bgCol or COLOR.stone2
        local nBgA = bgAlpha ~= nil and bgAlpha or (self._ghost and 0 or 0.78)
        local nBd = borderCol or COLOR.edge
        local nBdA = borderAlpha ~= nil and borderAlpha or (self._ghost and 0 or 0.75)
        local nHBd = hoverBorder or COLOR.edge2
        local nTint = icoCol or COLOR.text2
        local nHTint = hoverIco or COLOR.white
        if self._bgCol == nBg and self._bgAlpha == nBgA and self._borderCol == nBd
            and self._borderAlpha == nBdA and self._hoverBorder == nHBd
            and self._tint == nTint and self._hoverTint == nHTint then
            return
        end
        self._bgCol = nBg
        self._bgAlpha = nBgA
        self._borderCol = nBd
        self._borderAlpha = nBdA
        self._hoverBorder = nHBd
        self._tint = nTint
        self._hoverTint = nHTint
        paint(self._hovered)
    end
    function b:SetSoftDisabled(dis)
        local nd = dis and true or false
        if self._disabled == nd then return end
        self._disabled = nd
        paint(self._hovered)
    end
    b:SetScript("OnEnter", function() b._hovered = true; paint(true) end)
    b:SetScript("OnLeave", function() b._hovered = false; paint(false) end)
    b:SetScript("OnHide", function()
        if b._hovered then b._hovered = false; paint(false) end
    end)
    if onClick then UI.RowClick(b, scope, onClick) end
    return b
end

function UI.ActionButton(parent, width, height, iconName, label, style, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.border = UI.Border(b, style == "ember" and COLOR.emberRim or COLOR.edge2, 1)

    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    b.ico:SetSize(12, 12)
    ns.Media.SetIcon(b.ico, iconName)

    b.label = UI.Text(b, 13, COLOR.text, "strong")
    b.label:SetText(label or "")

    b._iconName = iconName
    b._labelText = label or ""
    b._useItemIco = false
    b._icoSize = 12
    b._splitVal = nil
    b._valCol = COLOR.gold
    b._frameless = false
    b._pressed = false
    b._hovered = false
    b._icoAnchorX = 8

    local function syncPress()
        local activeIco = b._useItemIco and b.itemIco or b.ico
        local py = b._pressed and -1 or 0
        if b._splitVal then
            activeIco:ClearAllPoints()
            activeIco:SetPoint("LEFT", b, "LEFT", 8, py)
            b.valFs:ClearAllPoints()
            b.valFs:SetPoint("RIGHT", b, "RIGHT", -10, py)
        else
            activeIco:ClearAllPoints()
            activeIco:SetPoint("LEFT", b, "LEFT", b._icoAnchorX, py)
        end
    end

    local function layoutContent()
        local activeIco = b._useItemIco and b.itemIco or b.ico
        local icoW = b._icoSize or 12
        local py = b._pressed and -1 or 0
        if b._splitVal then
            b._icoAnchorX = 8
            activeIco:ClearAllPoints()
            activeIco:SetPoint("LEFT", b, "LEFT", 8, py)
            b.valFs:ClearAllPoints()
            b.valFs:SetPoint("RIGHT", b, "RIGHT", -10, py)
            b.valFs:Show()
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", activeIco, "RIGHT", 6, 0)
            b.label:SetPoint("RIGHT", b.valFs, "LEFT", -6, 0)
            b.label:SetJustifyH("LEFT")
            b.label:SetWordWrap(false)
            return
        end
        if b.valFs then b.valFs:Hide() end
        b.label:SetJustifyH("CENTER")
        local rawW = b.label.GetStringWidth and b.label:GetStringWidth() or 0
        local txt = b.label.GetText and b.label:GetText() or ""
        local estW = (rawW and rawW > 0) and rawW or (#txt * 6.5)
        local tw = math.max(18, math.ceil(estW))
        local bw = (b.GetWidth and b:GetWidth()) or width
        if not ns.PlainNum(bw) or bw <= 0 then bw = width end
        local total = icoW + 6 + tw
        local startX = math.max(6, math.floor((bw - total) / 2))
        b._icoAnchorX = startX
        activeIco:ClearAllPoints()
        activeIco:SetPoint("LEFT", b, "LEFT", startX, py)
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT", activeIco, "RIGHT", 6, 0)
    end

    b._bgCol = style == "ember" and COLOR.emberSol or COLOR.stone2
    b._hoverBg = style == "ember" and COLOR.emberHover or COLOR.stone3
    b._bgAlpha = 1
    b._hoverBgAlpha = 1
    b._borderCol = style == "ember" and COLOR.emberRim or COLOR.edge
    b._borderAlpha = style == "ember" and 0.95 or 0.80
    b._hoverBorder = style == "ember" and COLOR.emberRim or COLOR.edge2
    b._hoverBorderAlpha = 0.95
    b._textCol = style == "ember" and COLOR.white or COLOR.text
    b._icoCol = nil
    b._disabled = false

    local function paint(hover)
        local fl = b._frameless
        if b._disabled then
            UI.SetColor(b.bg, COLOR.stone, fl and 0 or 0.90)
            b.border:SetColor(COLOR.edge, fl and 0 or 0.75)
            local dim = fl and COLOR.text3 or COLOR.textDim
            b.label:SetTextColor(dim[1], dim[2], dim[3], 1)
            if b._splitVal then
                b.valFs:SetTextColor(COLOR.textDim[1], COLOR.textDim[2], COLOR.textDim[3], 1)
            end
            if b._useItemIco then
                b.itemIco:SetVertexColor(1, 1, 1, 1)
                b.itemIco:SetAlpha(0.50)
                b.itemIco.keyline:SetAlpha(0.50)
            else
                b.ico:SetVertexColor(dim[1], dim[2], dim[3], 1)
            end
        else
            local ba = fl and (hover and 0.65 or 0) or (hover and b._hoverBgAlpha or b._bgAlpha)
            local bda = fl and (hover and 0.55 or 0) or (hover and b._hoverBorderAlpha or b._borderAlpha)
            UI.SetColor(b.bg, hover and b._hoverBg or (fl and COLOR.void or b._bgCol), ba)
            b.border:SetColor(hover and b._hoverBorder or b._borderCol, bda)
            local tc = hover and COLOR.white or b._textCol
            local ic = hover and COLOR.white or (b._icoCol or b._textCol)
            b.label:SetTextColor(tc[1], tc[2], tc[3], 1)
            if b._splitVal then
                local vc = b._valCol or COLOR.gold
                b.valFs:SetTextColor(vc[1], vc[2], vc[3], 1)
            end
            if b._useItemIco then
                b.itemIco:SetVertexColor(1, 1, 1, 1)
                b.itemIco:SetAlpha(1)
                b.itemIco.keyline:SetAlpha(0.9)
            else
                b.ico:SetVertexColor(ic[1], ic[2], ic[3], 1)
            end
        end
    end

    function b:SetAction(newIcon, newLabel)
        local nextIco = newIcon or self._iconName
        local nextLbl = newLabel ~= nil and newLabel or self._labelText
        if not self._useItemIco and self._splitVal == nil and self._iconName == nextIco and self._labelText == nextLbl then
            return
        end
        self._useItemIco = false
        self._icoSize = 12
        self._splitVal = nil
        self._itemTex = nil
        if self.itemIco then
            self.itemIco:Hide()
            self.itemIco.keyline:Hide()
        end
        self.ico:Show()
        if self._frameless then UI.FloatingShade(self, self.ico, true) end
        if newIcon and self._iconName ~= newIcon then
            self._iconName = newIcon
            ns.Media.SetIcon(self.ico, newIcon)
        end
        if newLabel ~= nil and self._labelText ~= newLabel then
            self._labelText = newLabel
            self.label:SetText(newLabel)
        end
        paint(self._hovered)
        layoutContent()
    end
    function b:SetItemAction(blizzTex, newLabel, valText, valCol)
        local bh = (self.GetHeight and self:GetHeight()) or height
        local sz = (ns.PlainNum(bh) and bh <= 24) and 15 or 16
        local nextSplit = (valText ~= nil and valText ~= "") and valText or nil
        local nextValCol = valCol or COLOR.gold
        local nextLbl = newLabel ~= nil and newLabel or self._labelText
        if self._useItemIco and self._itemTex == blizzTex and self._labelText == nextLbl
            and self._splitVal == nextSplit and self._valCol == nextValCol and self._icoSize == sz then
            return false
        end
        self._useItemIco = true
        self._itemTex = blizzTex
        self._icoSize = sz
        self._splitVal = nextSplit
        self._valCol = nextValCol
        -- Only item actions need a second texture with the client filter and a value.
        if not self.itemIco then self.itemIco = UI.ItemIcon(self, sz) else self.itemIco:SetSize(sz, sz) end
        ns.Media.SetTex(self.itemIco, blizzTex)
        self.itemIco:SetVertexColor(1, 1, 1, 1)
        self.itemIco:Show()
        self.itemIco.keyline:Show()
        self.ico:Hide()
        if self.ico._farmShade then self.ico._farmShade:Hide() end
        if newLabel ~= nil then
            self._labelText = newLabel
            self.label:SetText(newLabel)
        end
        if self._splitVal then
            local fsSz = (ns.PlainNum(bh) and bh <= 24) and 12 or 13
            if not self.valFs then
                self.valFs = UI.Text(self, fsSz, COLOR.gold, "num")
                self.valFs:SetJustifyH("RIGHT")
                UI.SetFloatingShadow(self.valFs, self._frameless)
            end
            ns.Media.SetFont(self.label, fsSz, "strong")
            ns.Media.SetFont(self.valFs, fsSz, "num")
            ns.Media.SetText(self.valFs, self._splitVal)
        end
        paint(self._hovered)
        layoutContent()
        return true
    end
    function b:SetFrameless(fl)
        local nf = fl and true or false
        if self._frameless ~= nf then
            self._frameless = nf
            UI.FloatingShade(self, self.ico, nf and not self._useItemIco)
            local bh = (self.GetHeight and self:GetHeight()) or height
            local fsSz = (self._splitVal and ns.PlainNum(bh) and bh <= 24) and 12 or 13
            UI.SetFloatingLegibility(self.label, nf, fsSz, "strong")
            UI.SetFloatingLegibility(self.valFs, nf, fsSz, "num")
            paint(self._hovered)
        end
    end
    function b:SetPalette(bgCol, hoverBg, borderCol, hoverBorder, textCol, icoCol, borderAlpha, bgAlpha)
        local nBg = bgCol or COLOR.stone2
        local nHBg = hoverBg or COLOR.stone3
        local nBgA = bgAlpha ~= nil and bgAlpha or 1
        local nBd = borderCol or COLOR.edge
        local nBdA = borderAlpha ~= nil and borderAlpha or 0.80
        local nHBd = hoverBorder or COLOR.edge2
        local nTxt = textCol or COLOR.text
        if self._bgCol == nBg and self._hoverBg == nHBg and self._bgAlpha == nBgA
            and self._borderCol == nBd and self._borderAlpha == nBdA
            and self._hoverBorder == nHBd and self._textCol == nTxt and self._icoCol == icoCol then
            return
        end
        self._bgCol = nBg
        self._hoverBg = nHBg
        self._bgAlpha = nBgA
        self._borderCol = nBd
        self._borderAlpha = nBdA
        self._hoverBorder = nHBd
        self._textCol = nTxt
        self._icoCol = icoCol
        paint(self._hovered)
    end
    function b:SetSoftDisabled(dis)
        local nd = dis and true or false
        if self._disabled == nd then return end
        self._disabled = nd
        if self._disabled and self._pressed then
            self._pressed = false
            syncPress()
        end
        paint(self._hovered)
    end
    function b:RefreshLayout()
        layoutContent()
    end

    layoutContent()
    paint(false)
    b:SetScript("OnEnter", function() b._hovered = true; paint(true) end)
    b:SetScript("OnLeave", function()
        b._hovered = false
        if b._pressed then b._pressed = false; syncPress() end
        paint(false)
    end)
    b:SetScript("OnMouseDown", function()
        if b._disabled then return end
        b._pressed = true
        syncPress()
    end)
    b:SetScript("OnMouseUp", function()
        if b._pressed then b._pressed = false; syncPress() end
    end)
    b:SetScript("OnHide", function()
        local wasHover = b._hovered
        b._hovered = false
        if b._pressed then b._pressed = false; syncPress() end
        if wasHover then paint(false) end
    end)
    if onClick then b:SetScript("OnClick", function(self, btn) onClick(self, btn) end) end
    return b
end

function UI.RectBorder(parent, target, color, alpha, thickness)
    local px = thickness or UI.Pixel(parent)
    local c = color or COLOR.edge
    local a = alpha or 1
    local b = {}
    local function edge()
        local t = parent:CreateTexture(nil, "BORDER")
        t:SetColorTexture(c[1], c[2], c[3], a)
        return t
    end
    b.top = edge()
    b.top:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
    b.top:SetPoint("TOPRIGHT", target, "TOPRIGHT", 0, 0)
    b.top:SetHeight(px)

    b.bottom = edge()
    b.bottom:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT", 0, 0)
    b.bottom:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 0, 0)
    b.bottom:SetHeight(px)

    b.left = edge()
    b.left:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
    b.left:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT", 0, 0)
    b.left:SetWidth(px)

    b.right = edge()
    b.right:SetPoint("TOPRIGHT", target, "TOPRIGHT", 0, 0)
    b.right:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 0, 0)
    b.right:SetWidth(px)

    b._r, b._g, b._b, b._a = c[1], c[2], c[3], a
    b._shown = true
    function b:SetColor(col, al)
        local na = al ~= nil and al or a
        local r, g, bl = col[1], col[2], col[3]
        if self._r == r and self._g == g and self._b == bl and self._a == na then return end
        self._r, self._g, self._b, self._a = r, g, bl, na
        self.top:SetColorTexture(r, g, bl, na)
        self.bottom:SetColorTexture(r, g, bl, na)
        self.left:SetColorTexture(r, g, bl, na)
        self.right:SetColorTexture(r, g, bl, na)
    end
    function b:SetShown(shown)
        local v = shown and true or false
        if self._shown == v then return end
        self._shown = v
        self.top:SetShown(v)
        self.bottom:SetShown(v)
        self.left:SetShown(v)
        self.right:SetShown(v)
    end
    return b
end

function UI.Border(parent, color, alpha, thickness)
    return UI.RectBorder(parent, parent, color, alpha, thickness)
end

function UI.Slab(parent, bgColor, bgAlpha, borderColor)
    local bg = parent:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(parent)
    UI.SetColor(bg, bgColor or COLOR.night, bgAlpha ~= nil and bgAlpha or 0.94)
    local border = UI.Border(parent, borderColor or COLOR.edge, 1)
    return bg, border
end

-- Keep the right edge under the pointer when the confirmation expands.
function UI.SyncClearButton(button, armed, label, empty)
    if button.armed ~= armed then
        button.armed = armed
        button:SetWidth(armed and 248 or 92)
        local c = COLOR
        if armed then
            button:SetPalette(c.emberBg, c.emberBgHover, c.ember, c.emberRim, c.emberRim, c.emberRim, 0.95)
        else
            button:SetPalette(c.stone2, c.stone3, c.edge2, c.text3, c.text2, c.text3, 0.70)
        end
    end
    button:SetAction("clear", armed and label or ns.L.STATS_RESET)
    button:SetSoftDisabled(empty)
end

function UI.Button(parent, width, height, label, style, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width, height)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    local border = UI.Border(btn, style == "ember" and COLOR.emberRim or COLOR.edge2, 1)
    local fs = UI.Text(btn, 13, COLOR.text, "strong")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetText(label or "")

    btn._style = style or "stone"
    btn._disabled = false
    btn._pressed = false

    local function syncPress()
        fs:ClearAllPoints()
        fs:SetPoint("CENTER", 0, btn._pressed and -1 or 0)
    end

    local function paint(hover)
        if btn._disabled then
            UI.SetColor(bg, COLOR.stone, 0.90)
            border:SetColor(COLOR.edge, 0.75)
            fs:SetTextColor(COLOR.textDim[1], COLOR.textDim[2], COLOR.textDim[3], 1)
        elseif btn._style == "ember" then
            UI.SetColor(bg, hover and COLOR.emberBgHover or COLOR.emberBg, 0.96)
            border:SetColor(hover and COLOR.emberRim or COLOR.ember, 0.95)
            fs:SetTextColor(COLOR.emberRim[1], COLOR.emberRim[2], COLOR.emberRim[3], 1)
        elseif btn._style == "gold" then
            UI.SetColor(bg, hover and COLOR.edge2 or COLOR.stone3, 1)
            border:SetColor(COLOR.gold, hover and 1 or 0.65)
            fs:SetTextColor(1, 1, 1, 1)
        elseif btn._style == "go" then
            -- The same calm surface with a green edge as the play button (UI.StylePlayback).
            UI.SetColor(bg, hover and COLOR.edge2 or COLOR.stone3, 1)
            border:SetColor(COLOR.ok, hover and 1 or 0.6)
            fs:SetTextColor(1, 1, 1, 1)
        elseif btn._style == "ghost" then
            UI.SetColor(bg, hover and COLOR.stone3 or COLOR.stone2, hover and 0.95 or 0.65)
            border:SetColor(hover and COLOR.edge2 or COLOR.edge, 1)
            fs:SetTextColor(COLOR.text[1], COLOR.text[2], COLOR.text[3], 1)
        else
            UI.SetColor(bg, hover and COLOR.stone3 or COLOR.stone2, 1)
            border:SetColor(hover and COLOR.text3 or COLOR.edge2, 1)
            fs:SetTextColor(COLOR.text[1], COLOR.text[2], COLOR.text[3], 1)
        end
    end
    paint(false)

    btn.bg = bg
    btn.border = border
    btn.label = fs
    function btn:SetStyle(nextStyle)
        if self._style == nextStyle then return end
        self._style = nextStyle
        paint(false)
    end
    function btn:SetSoftDisabled(dis)
        local nd = dis and true or false
        if self._disabled == nd then return end
        self._disabled = nd
        if self._disabled and self._pressed then self._pressed = false; syncPress() end
        paint(false)
    end
    btn:SetScript("OnEnter", function() paint(true) end)
    btn:SetScript("OnLeave", function()
        if btn._pressed then btn._pressed = false; syncPress() end
        paint(false)
    end)
    btn:SetScript("OnMouseDown", function()
        if btn._disabled then return end
        btn._pressed = true
        syncPress()
    end)
    btn:SetScript("OnMouseUp", function()
        if btn._pressed then btn._pressed = false; syncPress() end
    end)
    btn:SetScript("OnHide", function()
        if btn._pressed then btn._pressed = false; syncPress() end
    end)
    if onClick then
        btn:SetScript("OnClick", function(self, mouseBtn)
            if self._disabled then return end
            onClick(self, mouseBtn)
        end)
    end
    return btn
end

function UI.StylePlayback(button, running, resume, frameless, micro)
    local c, L = COLOR, ns.L
    if micro then
        local icon = running and c.gold or c.ok
        button:SetIcon(running and "pause" or "play")
        button:SetPalette(c.stone3, frameless and 0 or 1, running and c.stone3 or c.ok, icon, icon, c.white,
            frameless and 0 or running and 1 or 0.6)
    elseif running then
        button:SetAction("pause", L.BTN_PAUSE)
        button:SetPalette(c.stone3, c.edge2, c.edge2, c.gold, c.text, c.gold, 0.8)
    else
        button:SetAction("play", resume and L.BTN_RESUME or L.BTN_START)
        -- Green already means running. Red stays with warnings and confirmations.
        button:SetPalette(c.stone3, c.edge2, c.ok, c.ok, c.white, c.ok, 0.6)
    end
    button:SetFrameless(frameless)
end

-- A price change or a new drop moves its own stack. Anchor a scrolled
-- page to the first unchanged neighbour. Offset zero always follows the top.
function UI.HoldLootPosition(items, rows, field, offset, seen)
    for i = 1, #rows do
        local row = rows[i]
        local item = row[field]
        if not item then break end
        if (item.lastSerial or 0) <= seen and (item.totalValue or 0) == row._cVal then
            if items[offset + i] == item then return offset end
            local position = ns.Tracker.ItemPositions(items)[item]
            if position then return position - i end
        end
    end
    return offset
end

-- Both lists use the same two orders, with separate controls and scroll positions.
function UI.LootSortButton(parent, withLabel, change)
    local b = CreateFrame("Button", nil, parent)
    local L = ns.L
    b:SetSize(24, withLabel and 24 or 18)
    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    b.ico:SetSize(14, 14)
    b.ico:SetPoint("LEFT", 5, 0)
    b.tint = COLOR.text3
    if withLabel then
        b.label = UI.Text(b, 12, COLOR.text2, "body")
        b.label:SetPoint("LEFT", b.ico, "RIGHT", 4, 0)
    end
    function b:Sync(latest)
        if self.latest == latest then return end
        self.latest = latest
        ns.Media.SetIcon(self.ico, latest and "sort-latest" or "sort-value")
        UI.Tint(self.ico, self.hover and COLOR.white or self.tint)
        if self.label then
            ns.Media.SetText(self.label, latest and L.LOOT_BY_LATEST or L.LOOT_BY_VALUE)
            local w = self.label:GetStringWidth()
            self:SetWidth(28 + (ns.PlainNum(w) and w > 0 and math.ceil(w) or 104))
        end
    end
    local function tip(self)
        local t = _G.GameTooltip
        if not t then return end
        t:SetOwner(self, UI.TipAnchor(self))
        t:ClearLines()
        local gold, text = COLOR.gold, COLOR.text2
        t:AddLine(self.latest and L.LOOT_BY_LATEST or L.LOOT_BY_VALUE, gold[1], gold[2], gold[3])
        t:AddLine(self.latest and L.LOOT_SORT_TO_VALUE or L.LOOT_SORT_TO_LATEST, text[1], text[2], text[3], true)
        t:Show()
    end
    b:SetScript("OnEnter", function(self)
        self.hover = true
        UI.Tint(self.ico, COLOR.white)
        tip(self)
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false
        UI.Tint(self.ico, self.tint)
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    b:SetScript("OnClick", function(self)
        change(not self.latest)
        tip(self)
    end)
    return b
end

-- The rate can include grouping separators, /h and the estimate marker.
-- Use one column width for the whole list, even when only one page has a peak.
function UI.RateColumnWidth(peak, base)
    if peak >= 999999.5 * 10000 then return 118 end
    if peak >= 99999.5 * 10000 then return 90 end
    return base
end

-- Grouping is optional, digits are not. Only large custom stacks need
-- another measurement. All the amounts in these cells use whole units.
function UI.TableNumber(fs, text)
    if fs._farmSz == 12 then ns.Media.SetFont(fs, 13, "num") end
    ns.Media.SetText(fs, text)
    if #text < 10 or UI.TextWidth(fs) <= fs:GetWidth() then return end
    ns.Media.SetFont(fs, 12, "num")
    if UI.TextWidth(fs) > fs:GetWidth() then ns.Media.SetText(fs, (text:gsub("[.,]", ""))) end
end

-- Use one scale for both rates and across pages. No bar for a missing or negative rate.
function UI.RateBar(row, field, value, ceiling, color, offset, inlineWidth)
    local line = field.rate
    if not value or value <= 0 or ceiling <= 0 then
        if line then line:Hide(); field.track:Hide() end
        return
    end
    if not line then
        field.track = row:CreateTexture(nil, "BACKGROUND", nil, 2)
        if inlineWidth then
            field.track:SetPoint("RIGHT", field, "LEFT", -8, 0)
            field.track:SetHeight(4)
        else
            field.track:SetPoint("TOPRIGHT", field, "RIGHT", 0, -offset)
            field.track:SetSize(68, 2)
        end
        UI.SetColor(field.track, COLOR.edge)
        line = row:CreateTexture(nil, "ARTWORK")
        line:SetPoint("TOPLEFT", field.track, "TOPLEFT")
        line:SetHeight(inlineWidth and 4 or 2)
        UI.SetColor(line, color, 0.82)
        field.rate = line
    end
    if inlineWidth then field.track:SetWidth(inlineWidth) end
    line:SetWidth(math.max(1, math.floor((inlineWidth or 68) * value / ceiling + 0.5)))
    field.track:Show()
    line:Show()
end

-- Reuse the minimap disc for status dots and both ends of a switch.
function UI.Disc(parent, size, layer)
    local t = UI.Unsnap(parent:CreateTexture(nil, layer or "ARTWORK"))
    t:SetSize(size, size)
    ns.Media.SetIcon(t, "disc")
    return t
end

function UI.Tint(texture, color, alpha)
    texture:SetVertexColor(color[1], color[2], color[3], alpha or 1)
end

-- A soft reflection under text and icons.
function UI.Sheen(parent, height, tint)
    local t = parent:CreateTexture(nil, "BACKGROUND", nil, 2)
    t:SetPoint("TOPLEFT", 1, -1)
    t:SetPoint("TOPRIGHT", -1, -1)
    t:SetHeight(height)
    ns.Media.SetTex(t, ns.Media.SHEEN)
    UI.Tint(t, tint or COLOR.white)
    return t
end

-- A divider can light up to carry a state or an arrival. Color belongs in this
-- crisp line. A soft glow behind text turns muddy, above all on a translucent tile.
function UI.StateLine(parent)
    local t = UI.Unsnap(parent:CreateTexture(nil, "OVERLAY", nil, 3))
    ns.Media.SetTex(t, ns.Media.LIGHT)
    t:SetSize(150, 1)
    t:SetTexCoord(0.5, 1, 0.49, 0.51)
    UI.Tint(t, COLOR.edge2, 0)
    return t
end

-- A single glint on arrival. Leave the resting light in place when the
-- native animation ends, including after a hide or an interrupted fade.
function UI.ReflectOnce(texture)
    if not texture.CreateAnimationGroup then return end
    local group = texture._reflection
    if not group then
        texture:SetAlpha(0.52)
        group = texture:CreateAnimationGroup()
        local fade = group:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.52)
        fade:SetDuration(0.72)
        texture._reflection = group
    else
        group:Stop()
    end
    group:Play()
end

-- All list navigation uses the same bounds, including the last partial
-- page. Keep the tooltip in sync when the wheel moves under an arrow.
function UI.BindPages(up, down, step, size)
    local pair = { up = up, down = down }
    local function bind(button, direction)
        local function leave()
            if _G.GameTooltip and _G.GameTooltip:IsOwned(button) then _G.GameTooltip:Hide() end
        end
        local function tipForPage()
            if button._disabled then leave(); return end
            local tip = _G.GameTooltip
            if not tip then return end
            local L = ns.L
            local first = math.max(0, math.min(pair.last, pair.offset + direction * size))
            local total = pair.last + size
            local where = size == 1 and (first + 1) .. " / " .. total
                or L.LOOT_RANGE_FMT:format(first + 1, first + size, total)
            tip:SetOwner(button, UI.TipAnchor(button))
            tip:ClearLines()
            UI.TipHeader(tip, direction < 0 and L.NAV_PREV or L.NAV_NEXT, COLOR.text, where, COLOR.text2)
            if first > 0 and first < pair.last then
                UI.TipHint(tip, L.TIP_KEY_RCLICK, direction < 0 and L.NAV_FIRST or L.NAV_LAST)
            end
            tip:Show()
        end
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:HookScript("OnEnter", tipForPage)
        button:HookScript("OnLeave", leave)
        button:HookScript("OnHide", leave)
        button:SetScript("OnClick", function(self, mouse)
            if not self._disabled then step(direction * (mouse == "RightButton" and pair.last or size)) end
        end)
        function button:SyncPage(blocked)
            self:SetShown(pair.last > 0)
            self:SetSoftDisabled(blocked)
            if self._hovered then tipForPage() end
        end
    end
    bind(up, -1)
    bind(down, 1)
    function pair:Sync(offset, last)
        if self.offset == offset and self.last == last then return end
        self.offset, self.last = offset, last
        up:SyncPage(offset <= 0)
        down:SyncPage(offset >= last)
    end
    return pair
end

-- List headers only allocate buttons when the first row overflows.
function UI.PageSteps(parent, step, size, inset, y)
    local up = UI.IconButton(parent, 24, "chevron-up", COLOR.text2, COLOR.white, nil, true)
    local down = UI.IconButton(parent, 24, "chevron-down", COLOR.text2, COLOR.white, nil, true)
    up:SetPoint("TOPRIGHT", -24 - (inset or 0), y or -1)
    down:SetPoint("TOPRIGHT", -(inset or 0), y or -1)
    return UI.BindPages(up, down, step, size)
end

function UI.Switch(parent, getVal, setVal, scope)
    local sw = CreateFrame("Button", nil, parent)
    sw:SetSize(34, 20)
    local left, right = UI.Disc(sw, 18, "BACKGROUND"), UI.Disc(sw, 18, "BACKGROUND")
    left:SetPoint("LEFT", 0, 0)
    right:SetPoint("RIGHT", 0, 0)
    local bg = sw:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", left, "TOP", 0, 0)
    bg:SetPoint("BOTTOMRIGHT", right, "BOTTOM", 0, 0)
    local knob = UI.Disc(sw, 14)

    sw._hovered = false
    sw._disabled = false

    local function sync()
        local on = getVal() and true or false
        if sw._syncOn == on and sw._syncDis == sw._disabled
            and sw._syncHov == sw._hovered and sw._syncMuted == sw._muted then return end
        if sw._syncOn ~= on then
            knob:ClearAllPoints()
            knob:SetPoint("CENTER", on and right or left, "CENTER", 0, 0)
        end
        sw._syncOn, sw._syncDis, sw._syncHov, sw._syncMuted = on, sw._disabled, sw._hovered, sw._muted
        sw:SetAlpha(sw._disabled and 0.42 or 1)
        local track = on and (sw._hovered and COLOR.ember or COLOR.emberSol)
            or (sw._hovered and COLOR.textDim or COLOR.edge2)
        if sw._muted then track = sw._hovered and COLOR.textDim or on and COLOR.selected or COLOR.edge end
        UI.SetColor(bg, track)
        UI.Tint(left, track)
        UI.Tint(right, track)
        local ink = (on or sw._hovered) and COLOR.white or COLOR.text2
        if sw._muted and not sw._hovered then ink = COLOR.text3 end
        UI.Tint(knob, ink)
    end

    local function flip()
        if sw._disabled then return end
        setVal(not getVal())
        sync()
    end

    UI.RowClick(sw, scope, flip)
    sw:SetScript("OnEnter", function() sw._hovered = true; sync() end)
    sw:SetScript("OnLeave", function() sw._hovered = false; sync() end)
    function sw:Sync(muted) self._muted = muted; sync() end
    sync()
    return sw
end

-- Sizes shared by every page of the window, as in HIVE Guild Tools and HIVE Combat.
UI.ROW_H, UI.BOX_PAD = 34, 12

-- Small spaced caps over a box: HIVE's own words only.
function UI.Caption(parent, text, color, size)
    local fs = UI.Text(parent, size or 12, color or COLOR.text2, "section")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetText(ns.Upper(text or ""))
    return fs
end

-- A box of settings under its caption. Add rows from top to bottom, a hairline between them.
function UI.Box(parent, x, y, width, title)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", x, y - (title and 20 or 0))
    box:SetSize(width, 2)
    UI.Panel(box)
    if title then
        box.caption = UI.Caption(parent, title)
        box.caption:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 6)
    end
    box.inner, box.used, box.lines = width - 2 * UI.BOX_PAD, 0, {}
    box.entries = {}
    function box:Add(row, height, joined)
        local h = height or row:GetHeight()
        if self.used > 0 and not joined then
            local line = self:CreateTexture(nil, "ARTWORK")
            line:SetPoint("TOPLEFT", UI.BOX_PAD, -self.used)
            line:SetSize(self.inner, 1)
            UI.SetColor(line, COLOR.edge, 0.54)
            self.lines[#self.lines + 1] = line
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self, "TOPLEFT", UI.BOX_PAD, -self.used - math.floor((h - row:GetHeight()) / 2))
        self.entries[#self.entries + 1] = { row = row, height = h }
        self.used = self.used + h
        self:SetHeight(self.used)
        return row
    end
    -- HUD boxes have one divider between each pair of visible controls.
    function box:Reflow()
        local offset, lines = 0, 0
        for _, entry in ipairs(self.entries) do
            local row, h = entry.row, entry.height
            if row:IsShown() then
                if offset > 0 then
                    lines = lines + 1
                    local line = self.lines[lines]
                    line:ClearAllPoints()
                    line:SetPoint("TOPLEFT", UI.BOX_PAD, -offset)
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", self, "TOPLEFT", UI.BOX_PAD, -offset - math.floor((h - row:GetHeight()) / 2))
                offset = offset + h
            end
        end
        for i, line in ipairs(self.lines) do line:SetShown(i <= lines) end
        self.used = offset
        self:SetHeight(offset)
    end
    return box
end

-- Adjacent groups share the page background as their gutter. Only
-- floating windows need an outline against the game world.
function UI.Panel(parent, top, color)
    local bg = parent:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetPoint("TOPLEFT", 0, -(top or 0))
    bg:SetPoint("BOTTOMRIGHT", 0, 0)
    UI.SetColor(bg, color or COLOR.stone, 1)
    return bg
end

-- A name on the left. Put the choice at its right edge.
function UI.Row(parent, width, label, height)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, height or UI.ROW_H)
    row.label = UI.Text(row, 13, COLOR.text, "body")
    row.label:SetPoint("LEFT", 0, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetText(label)
    return row
end

-- Switch row: the whole row is clickable. A second line only where the name needs it.
function UI.Toggle(parent, width, label, subtext, getVal, setVal, rowHeight)
    local INSET = 44
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, rowHeight or (subtext and 48 or UI.ROW_H))

    local hoverBg = row:CreateTexture(nil, "BACKGROUND")
    hoverBg:SetPoint("TOPLEFT", row, "TOPLEFT", -UI.BOX_PAD + 1, 0)
    hoverBg:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", UI.BOX_PAD - 1, 0)
    UI.SetColor(hoverBg, COLOR.stone2, 0)

    local sw = UI.Switch(row, getVal, setVal)
    sw:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.sw = sw

    local lbl = UI.Text(row, 13, COLOR.text, "body")
    lbl:SetPoint("LEFT", row, "LEFT", 0, subtext and 8 or 0)
    lbl:SetWidth(width - INSET)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    lbl:SetText(label)
    row.label = lbl

    if subtext then
        local sub = UI.Text(row, 12, COLOR.text3, "body")
        sub:SetPoint("LEFT", row, "LEFT", 0, -9)
        sub:SetWidth(width - INSET)
        sub:SetJustifyH("LEFT")
        sub:SetWordWrap(false)
        sub:SetText(subtext)
        row.sub = sub
    end

    local hovered = false
    row._disabled = false
    local syncInit, syncDis, syncHov = false, nil, nil
    local function sync()
        local dis = row._disabled
        local hov = hovered and not dis
        sw._disabled, sw._hovered = dis, hov
        sw:Sync()
        if syncInit and syncDis == dis and syncHov == hov then return end
        syncInit, syncDis, syncHov = true, dis, hov
        row:SetAlpha(dis and 0.46 or 1)
        UI.SetColor(hoverBg, COLOR.stone2, hov and 0.42 or 0)
        local lc = hov and COLOR.white or COLOR.text
        lbl:SetTextColor(lc[1], lc[2], lc[3], 1)
    end
    local function flip()
        if row._disabled then return end
        setVal(not getVal())
        sync()
    end
    local function enter()
        hovered = true
        sync()
        local tip = row.tip and _G.GameTooltip
        if not tip then return end
        tip:SetOwner(row, UI.TipAnchor(row, "SIDE"))
        tip:ClearLines()
        UI.TipHeader(tip, label, COLOR.text)
        tip:AddLine(row.tip, COLOR.text2[1], COLOR.text2[2], COLOR.text2[3], true)
        tip:Show()
    end
    local function leave()
        hovered = false
        sync()
        if row.tip and _G.GameTooltip then _G.GameTooltip:Hide() end
    end
    sw:SetScript("OnClick", flip)
    row:SetScript("OnClick", flip)
    sw:SetScript("OnEnter", enter)
    sw:SetScript("OnLeave", leave)
    row:SetScript("OnEnter", enter)
    row:SetScript("OnLeave", leave)
    function row:Sync() sync() end
    function row:SetSoftDisabled(dis)
        local nd = dis and true or false
        if self._disabled == nd then return end
        self._disabled = nd
        sync()
    end
    function row:SetNote(txt)
        local norm = (txt and txt ~= "") and txt or nil
        if self._note == norm then return end
        self._note = norm
        if norm then
            if not self.noteFs then
                self.noteFs = UI.Hint(self, 12)
                self.noteFs:SetPoint("RIGHT", sw, "LEFT", -8, 0)
                self.noteFs:SetJustifyH("RIGHT")
            end
            local noteFs = self.noteFs
            ns.Media.SetText(noteFs, norm)
            noteFs:Show()
            local nw = noteFs.GetStringWidth and noteFs:GetStringWidth() or (#norm * 6.5)
            lbl:SetWidth(math.max(80, width - INSET - math.ceil(nw) - 12))
        else
            self.noteFs:Hide()
            lbl:SetWidth(width - INSET)
        end
    end
    sync()
    return row
end

-- Segments are sized by their label width (never clipped), spare space is shared evenly.
-- Keep the red underline exclusive to page navigation.
function UI.Segmented(parent, width, height, options, getVal, setVal)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height)
    UI.Panel(box, 0, COLOR.night)
    local buttons = {}
    local n = #options
    local inner = width - 2
    box._disabled = false

    local syncInit, syncCur, syncDis, syncHover = false, nil, nil, nil
    local function sync()
        local cur = getVal()
        local dis = box._disabled
        local hov = (not dis) and box._hoverIdx or nil
        if syncInit and syncCur == cur and syncDis == dis and syncHover == hov then return end
        syncInit, syncCur, syncDis, syncHover = true, cur, dis, hov
        box:SetAlpha(dis and 0.42 or 1)
        for i = 1, n do
            local b = buttons[i]
            local active = (options[i].value == cur)
            local isHov = (hov == i)
            UI.SetColor(b.bg, active and COLOR.selected or COLOR.stone3, active and 1 or (isHov and 0.65 or 0))
            local tc = active and COLOR.white or (isHov and COLOR.text or COLOR.text2)
            b.fs:SetTextColor(tc[1], tc[2], tc[3], 1)
            if b.icon then UI.Tint(b.icon, active and COLOR.white or COLOR.text3) end
        end
    end

    local natural, total = {}, 0
    for i = 1, n do
        local opt = options[i]
        local b = CreateFrame("Button", nil, box)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetPoint("TOPLEFT", 1, -1)
        b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
        b.fs = UI.Text(b, height < 22 and 12 or 13, COLOR.text2, "strong")
        b.fs:SetText(opt.label)
        local extra = 0
        if opt.icon then
            b.icon = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
            b.icon:SetSize(16, 16)
            ns.Media.SetIcon(b.icon, opt.icon)
            extra = 22
        elseif opt.dotColor then
            local dot = b:CreateTexture(nil, "ARTWORK")
            dot:SetSize(6, 6)
            UI.SetColor(dot, opt.dotColor, 1)
            b.dot = dot
            extra = 10
        end
        b:SetScript("OnClick", function()
            if box._disabled then return end
            setVal(opt.value)
            sync()
        end)
        b:SetScript("OnEnter", function(self) self._hover = true; box._hoverIdx = i; sync() end)
        b:SetScript("OnLeave", function(self)
            self._hover = false
            if box._hoverIdx == i then box._hoverIdx = nil end
            sync()
        end)
        local tw = b.fs.GetStringWidth and b.fs:GetStringWidth() or 0
        if not ns.PlainNum(tw) or tw <= 0 then tw = #tostring(opt.label or "") * 7 end
        natural[i] = math.ceil(tw) + 14 + extra
        total = total + natural[i]
        buttons[i] = b
    end

    local x = 1
    for i = 1, n do
        local w
        if total <= inner then
            w = natural[i] + math.floor((inner - total) / n)
        else
            w = math.floor(natural[i] * inner / total)
        end
        if i == n then w = inner - (x - 1) end
        local b = buttons[i]
        b:SetSize(w, height - 2)
        b:SetPoint("LEFT", box, "LEFT", x, 0)
        if b.icon then
            b.fs:SetPoint("CENTER", 11, 0)
            b.icon:SetPoint("RIGHT", b.fs, "LEFT", -6, 0)
        elseif b.dot then
            local tw = b.fs.GetStringWidth and b.fs:GetStringWidth() or (#tostring(options[i].label or "") * 6.5)
            local span = 6 + 5 + math.ceil(tw)
            local ox = math.max(4, math.floor((w - span) / 2))
            b.dot:SetPoint("LEFT", b, "LEFT", ox, 0)
            b.fs:SetPoint("LEFT", b.dot, "RIGHT", 5, 0)
        else
            b.fs:SetPoint("CENTER", 0, 0)
        end
        x = x + w
    end
    box.buttons = buttons
    box.Sync = sync
    function box:SetSoftDisabled(dis)
        self._disabled = dis and true or false
        sync()
    end
    sync()
    return box
end

-- Work in whole percentage points, including the native slider's step and
-- bounds. Only the settings layer stores fractions.
function UI.PercentSlider(parent, width, label, minV, maxV, defaultVal, getVal, setVal, fmtVal)
    local step, thumbSize = 5, 16
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 38)
    row._disabled = false

    local lbl = UI.Text(row, 13, COLOR.text, "body")
    lbl:SetPoint("TOPLEFT", 0, 0)
    ns.Media.SetText(lbl, label)

    local reset = CreateFrame("Button", nil, row)
    reset:SetPoint("TOPRIGHT", 0, 2)
    reset:SetHeight(20)
    local valFs = UI.Text(reset, 13, COLOR.text, "num")
    valFs:SetPoint("TOPRIGHT", 0, -2)
    local icon = UI.Unsnap(reset:CreateTexture(nil, "ARTWORK"))
    icon:SetSize(14, 14)
    icon:SetPoint("RIGHT", valFs, "LEFT", -5, 0)
    ns.Media.SetIcon(icon, "reset")
    row.reset, row.value, row.resetIcon = reset, valFs, icon

    local sl = CreateFrame("Slider", nil, row)
    row.slider = sl
    sl:SetPoint("TOPLEFT", 0, -18)
    sl:SetPoint("TOPRIGHT", 0, -18)
    sl:SetHeight(16)
    sl:SetOrientation("HORIZONTAL")
    sl:SetMinMaxValues(minV, maxV)
    sl:SetValueStep(step)
    sl:SetObeyStepOnDrag(true)

    local function position(v)
        return thumbSize / 2 + (width - thumbSize) * (v - minV) / (maxV - minV)
    end
    local track = sl:CreateTexture(nil, "BACKGROUND")
    track:SetHeight(4)
    track:SetPoint("LEFT", sl, "LEFT", 0, 0)
    track:SetPoint("RIGHT", sl, "RIGHT", 0, 0)
    UI.SetColor(track, COLOR.edge2)

    local fill = sl:CreateTexture(nil, "ARTWORK")
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)

    local tick = sl:CreateTexture(nil, "ARTWORK", nil, 1)
    tick:SetSize(1, 10)
    tick:SetPoint("CENTER", track, "LEFT", math.floor(position(defaultVal) + 0.5), 0)
    UI.SetColor(tick, COLOR.text3)

    local thumb = UI.Disc(sl, thumbSize, "OVERLAY")
    UI.Tint(thumb, COLOR.white)
    sl:SetThumbTexture(thumb)

    local lastV, lastDis, lastOvr, updating, hovered
    local function paintChrome()
        local disabled = row._disabled
        local color = disabled and COLOR.textDim or hovered and COLOR.white or COLOR.text2
        valFs:SetTextColor(color[1], color[2], color[3], 1)
        UI.Tint(icon, hovered == reset and COLOR.white or COLOR.text3)
        UI.SetColor(fill, disabled and COLOR.edge2 or hovered == sl and COLOR.emberRim or COLOR.ember)
    end
    local function paintValue(v)
        fill:SetWidth(position(v))
        local text = row._disabled and row._overrideText or fmtVal and fmtVal(v) or ("%d%%"):format(v)
        ns.Media.SetText(valFs, text)
        local changed = not row._disabled and v ~= defaultVal
        icon:SetShown(changed)
        reset:SetWidth(math.max(48, UI.TextWidth(valFs) + (changed and 24 or 6)))
    end
    local function enter(self)
        if row._disabled then return end
        hovered = self
        paintChrome()
        local tip = self == reset and _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, label, COLOR.text)
        UI.TipHint(tip, ns.L.TIP_KEY_WHEEL, ("±%d%%"):format(step))
        UI.TipHint(tip, ns.L.TIP_KEY_LCLICK, ns.L.SLIDER_RESET:format(defaultVal))
        tip:Show()
    end
    local function leave(self)
        if hovered ~= self then return end
        hovered = nil
        paintChrome()
        local tip = _G.GameTooltip
        if tip and tip:IsOwned(self) then tip:Hide() end
    end
    local function change(v)
        if row._disabled or not row:IsVisible() then return end
        v = math.max(minV, math.min(maxV, v))
        if v ~= lastV then sl:SetValue(v) end
    end
    local function wheel(_, delta)
        if not ns.PlainNum(delta) or delta == 0 then return end
        local index = (lastV - minV) / step
        change(minV + (delta > 0 and math.floor(index) + 1 or math.ceil(index) - 1) * step)
    end
    for _, control in ipairs({ sl, reset }) do
        control:SetScript("OnEnter", enter)
        control:SetScript("OnLeave", leave)
        control:SetScript("OnHide", leave)
        control:SetScript("OnMouseWheel", wheel)
    end
    reset:SetScript("OnClick", function() change(defaultVal) end)
    sl:SetScript("OnValueChanged", function(_, v)
        if updating or row._disabled or not ns.PlainNum(v) or not row:IsVisible() then return end
        local snapped = math.floor((v - minV) / step + 0.5) * step + minV
        snapped = math.max(minV, math.min(maxV, snapped))
        if snapped == lastV then return end
        lastV = snapped
        paintValue(snapped)
        setVal(snapped / 100)
    end)

    function row:Sync()
        local v = math.floor(getVal() * 100 + 0.5)
        local dis, ovr = self._disabled, self._overrideText
        if v == lastV and dis == lastDis and ovr == lastOvr then return end
        if dis ~= lastDis then
            if dis and hovered then leave(hovered) end
            self:SetAlpha(dis and 0.42 or 1)
            sl:EnableMouse(not dis)
            sl:EnableMouseWheel(not dis)
            reset:EnableMouse(not dis)
            reset:EnableMouseWheel(not dis)
            paintChrome()
        end
        lastV, lastDis, lastOvr = v, dis, ovr
        updating = true
        sl:SetValue(v)
        updating = false
        paintValue(v)
    end
    function row:SetSoftDisabled(dis, overrideText)
        self._disabled, self._overrideText = dis and true or false, overrideText
        self:Sync()
    end
    row:Sync()
    return row
end

-- ---------------------------------------------------------------------------
-- Unified 4-zone native GameTooltip helpers (100% compatible with Blizzard/ElvUI/TipTac)
-- ---------------------------------------------------------------------------
function UI.TipAnchor(owner, preferred)
    if preferred == "SIDE" then
        if owner and owner.GetCenter and UIParent and UIParent.GetWidth then
            local cx = owner:GetCenter()
            local sw = UIParent:GetWidth()
            if ns.PlainNum(cx) and ns.PlainNum(sw) and sw > 0 and cx > sw * 0.55 then
                return "ANCHOR_LEFT"
            end
        end
        return "ANCHOR_RIGHT"
    end
    if owner and owner.GetCenter and UIParent and UIParent.GetHeight then
        local _, cy = owner:GetCenter()
        local sh = UIParent:GetHeight()
        if ns.PlainNum(cy) and ns.PlainNum(sh) and sh > 0 and cy > sh * 0.70 then
            return "ANCHOR_BOTTOM"
        end
    end
    return "ANCHOR_TOP"
end

function UI.TipIcon(path, isBlizz)
    if not path then return "" end
    if isBlizz then
        return ("|T%s:14:14:0:0:64:64:4:60:4:60|t "):format(tostring(path))
    end
    return ("|T%s:14:14:0:0|t "):format(tostring(path))
end

function UI.TipHeader(tip, title, titleCol, rightTxt, rightCol, iconPath, isBlizz)
    if not tip then return end
    local tc = titleCol or COLOR.gold
    local rc = rightCol or COLOR.text3
    local prefix = iconPath and UI.TipIcon(iconPath, isBlizz) or ""
    local left = prefix .. tostring(title or "")
    if rightTxt and rightTxt ~= "" and tip.AddDoubleLine then
        tip:AddDoubleLine(left, tostring(rightTxt), tc[1], tc[2], tc[3], rc[1], rc[2], rc[3])
    elseif rightTxt and rightTxt ~= "" then
        tip:AddLine(left .. " · " .. tostring(rightTxt), tc[1], tc[2], tc[3])
    else
        tip:AddLine(left, tc[1], tc[2], tc[3])
    end
end

function UI.TipRow(tip, leftTxt, rightTxt, leftCol, rightCol)
    if not tip then return end
    local lc = leftCol or COLOR.text2
    local rc = rightCol or COLOR.text
    if tip.AddDoubleLine then
        tip:AddDoubleLine(tostring(leftTxt or ""), tostring(rightTxt or ""), lc[1], lc[2], lc[3], rc[1], rc[2], rc[3])
    else
        tip:AddLine(tostring(leftTxt or "") .. ": " .. tostring(rightTxt or ""), lc[1], lc[2], lc[3])
    end
end

function UI.TipHint(tip, keyTxt, actTxt)
    UI.TipRow(tip, keyTxt, actTxt, COLOR.text, COLOR.text3)
end

function UI.TipSpacer(tip)
    if tip and tip.AddLine then tip:AddLine(" ") end
end

function UI.AddReceipts(tip, stats)
    local L = ns.L
    UI.TipRow(tip, L.GOLD_RECEIVED, ns.FormatCoins(stats.receivedCopper), COLOR.okText, COLOR.okText)
    if stats.salesCopper > 0 then
        if stats.rawCopper > 0 then UI.TipRow(tip, L.GOLD_COINS, ns.FormatCoins(stats.rawCopper)) end
        UI.TipRow(tip, L.GOLD_SALES, ns.FormatCoins(stats.salesCopper))
    end
    if stats.unvaluedSalesCopper > 0 then
        local c = COLOR.amber
        tip:AddLine(L.GOLD_EXCLUDED:format(ns.FormatCoins(stats.unvaluedSalesCopper)), c[1], c[2], c[3], true)
    end
    if stats.unsoldCopper > 0 then
        UI.TipSpacer(tip)
        local mark = stats.ahEstCopper > 0 and "*" or ""
        UI.TipRow(tip, L.GOLD_UNSOLD, ns.FormatCoins(stats.unsoldCopper) .. mark, COLOR.text2, COLOR.goldCoin)
    end
end

-- What the session value is made of, in exact coins so the rows add up to the last line.
-- Costs come straight after the safe part: they were paid out of it.
function UI.AddBreakdown(tip, v, showSafe, showNet)
    local L, prices = ns.L, ns.db.prices
    local repairs = prices.deductRepairs and v.repairCopper or 0
    local consumables = prices.deductConsumables and v.consumableCopper or 0
    local costs, estimate = repairs + consumables, v.ahEstCopper
    if showSafe or estimate > 0 or costs > 0 then
        UI.TipRow(tip, L.STATS_CONFIRMED, ns.FormatCoins(v.confirmed), COLOR.text2, COLOR.okText)
    end
    if repairs > 0 then
        UI.TipRow(tip, L.REPAIRS, "-" .. ns.FormatCoins(repairs), COLOR.text2, COLOR.amber)
    end
    if consumables > 0 then
        UI.TipRow(tip, L.CONSUMABLES, "-" .. ns.FormatCoins(consumables), COLOR.text2, COLOR.amber)
    end
    if estimate > 0 then
        UI.TipRow(tip, L.STATS_AH_EST, ns.FormatCoins(estimate), COLOR.text2, COLOR.goldCoin)
        if (v.demonicRuneCopper or 0) > 0 then
            UI.TipRow(tip, L.TIP_DEMONIC_RUNE_INCL:format(v.demonicRuneCount or 0),
                ns.FormatCoins(v.demonicRuneCopper), COLOR.text3, COLOR.goldCoin)
        end
    end
    if showNet or costs > 0 then
        local net = v.confirmed + estimate - costs
        UI.TipRow(tip, L.NET_VALUE, (net < 0 and "-" or "") .. ns.FormatCoins(math.abs(net)) .. (estimate > 0 and "*" or ""),
            COLOR.text2, UI.MoneyColor(net, true))
    end
end

-- Amounts are cut off, not rounded, when shown. Cutting two parts on their own can lose a
-- coin against their total, so the second part takes whatever the shown first one leaves.
function UI.SplitShown(total, first)
    local size = math.max(math.abs(total), math.abs(first), math.abs(total - first))
    -- The total loses its silver from 100g on. Its parts follow it, not their own size.
    local whole = math.abs(total) >= 1000000
    if math.abs(total) < 100 and size >= 100 then return first, total - first, "coins" end
    local unit = whole and 10000 or (size >= 100 and 100 or 1)
    local function cut(v) return (v < 0 and -1 or 1) * math.floor(math.abs(v) / unit) * unit end
    local shown = cut(first)
    return shown, cut(total) - shown, whole
end

-- Keep actual expenses. When cutting off coins would change the balance,
-- show the extra precision instead of charging the difference to repairs.
function UI.FitTiles(first, second, costs, whole)
    local total = first + second - costs
    local unit = whole and 10000 or 100
    local function cut(v) return (v < 0 and -1 or 1) * math.floor(math.abs(v) / unit) * unit end
    if costs > 0 and (costs < unit or math.abs(total) < unit
        or (not whole and math.max(first, second, costs) >= 10000000)
        or cut(first) + cut(second) - cut(costs) ~= cut(total)) then
        return total, first, second, costs, "coins"
    end
    if first + second < 100 then return total, first, second, costs, false end
    local shownTotal, shownFirst, shownCosts = cut(total), cut(first), cut(costs)
    return shownTotal, shownFirst, shownTotal + shownCosts - shownFirst, shownCosts, whole
end

-- Silver stays on an amount above 100g as long as the value it adds up to shows silver.
function UI.PartText(copper, whole)
    local size = math.abs(copper)
    if whole == "coins" then
        if size % 10000 == 0 then return ns.FormatGold(copper, true) end
        local text = ns.FormatCoins(size)
        if size % 100 == 0 then text = text:gsub(" 00c$", "") end
        return (copper < 0 and "-" or "") .. text
    end
    if whole and size < 1000000 then return ("%dg"):format(copper / 10000) end
    return ns.FormatGold(copper, whole or size < 10000)
end

-- A pull can be announced before lockdown starts. Close editors on the
-- event itself, even when the HUD is hidden and no loot arrives.
ns.On("LOGIN_UI", function()
    UI.inCombat = InCombatLockdown()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() UI.inCombat = true end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() UI.inCombat = false end)
end)

function UI.InputLocked()
    return UI.inCombat or InCombatLockdown()
end

-- Only listen for outside clicks while typing. The game keeps its bindings
-- when the menu opens and gets them back on the first click into the world.
function UI.EditBox(parent, name)
    local edit = CreateFrame("EditBox", name, parent)
    edit:SetAutoFocus(false)
    edit:ClearFocus()
    edit:SetScript("OnEditFocusGained", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
    edit:SetScript("OnEditFocusLost", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
    edit:SetScript("OnEvent", function(self, event, button)
        if event == "GLOBAL_MOUSE_UP" then
            if ns.PlainStr(button) and button == "LeftButton" then
                self:UnregisterEvent(event)
                -- OnClick can still follow this release. A drag may skip it entirely.
                C_Timer.After(0, function() self._dismissing = nil end)
            end
            return
        end
        local over = self:IsMouseOver()
        if not ns.Plain(over) or over then return end
        if self._opener and ns.PlainStr(button) and button == "LeftButton" then
            local onRow = self._opener:IsMouseOver()
            if ns.Plain(onRow) and onRow then
                self._dismissing = true
                self:RegisterEvent("GLOBAL_MOUSE_UP")
            end
        end
        self:ClearFocus()
    end)
    return edit
end

-- Enter and an outside click save the same way in the window and both HUDs.
-- Escape, a pull and a goal changed elsewhere discard the draft.
function UI.GoalEditBox(parent, name)
    local edit = UI.EditBox(parent, name)
    edit:SetNumeric(true)
    edit:SetMaxLetters(6)
    edit:HookScript("OnEditFocusGained", function(self) self._initialGoal = ns.db.hud.goldGoal end)
    edit:HookScript("OnEditFocusLost", function(self)
        local initial = self._initialGoal
        self._initialGoal = nil
        if initial == ns.db.hud.goldGoal and not UI.InputLocked() then
            ns.SetGoldGoal(self:GetText())
        end
    end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEscapePressed", function(self)
        self._initialGoal = nil
        self:ClearFocus()
    end)
    return edit
end

function UI.MakeDraggable(frame, isLockedFn, onMoved, onDragStart)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if isLockedFn and isLockedFn() then return end
        if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
        if onDragStart then onDragStart(self) end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if onMoved then
            local pt, _, relPt, x, y = self:GetPoint(1)
            onMoved(pt, relPt, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5))
        end
    end)
end
