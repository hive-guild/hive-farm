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
    text     = { 0.933, 0.941, 0.953 }, -- #eef0f3
    text2    = { 0.745, 0.773, 0.816 }, -- #bec5d0 (crisp readability on obsidian)
    text3    = { 0.635, 0.675, 0.733 }, -- #a2acbb (lifted for clean 12px legibility)
    textDim  = { 0.459, 0.494, 0.553 }, -- #757e8d (~4.4:1 disabled contrast on obsidian)
    ember    = { 0.941, 0.176, 0.294 }, -- #f02d4b (2px signature accents & borders)
    emberSol = { 0.784, 0.102, 0.224 }, -- #c81a39 (5.74:1 with white)
    emberHover = { 0.855, 0.125, 0.247 }, -- #da203f (4.85:1 AA with white)
    emberRim = { 1.000, 0.420, 0.478 }, -- #ff6b7a
    emberBg  = { 0.188, 0.090, 0.122 }, -- #30171f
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

local EMERALD_BG = { 0.067, 0.196, 0.129 }
local EMERALD_HOVER = { 0.094, 0.275, 0.180 }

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

function UI.AddSheen(parent, height)
    local s = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    s:SetPoint("TOPLEFT", parent, "TOPLEFT", 1, -1)
    s:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -1, -1)
    s:SetHeight(height or 26)
    ns.Media.SetTex(s, ns.Media.SHEEN)
    return s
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

function UI.IconButton(parent, size, iconName, tint, hoverTint, onClick, ghost)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.border = UI.Border(b, COLOR.edge, ghost and 0 or 0.75)

    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    local icoSz = ghost and (size >= 22 and 16 or 14) or math.max(12, math.floor(size * 0.56 + 0.5))
    b.ico:SetSize(icoSz, icoSz)
    b.ico:SetPoint("CENTER", 0, 0)
    ns.Media.SetTex(b.ico, ns.Media.Icon(iconName))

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
            b.border:SetColor(COLOR.edge, (b._ghost or fl) and 0 or 0.70)
            local dc = fl and COLOR.text2 or COLOR.textDim
            b.ico:SetVertexColor(dc[1], dc[2], dc[3], fl and 0.65 or 0.90)
        elseif fl then
            UI.SetColor(b.bg, b._bgCol, 0)
            b.border:SetColor(b._borderCol, 0)
            local tc = hover and b._hoverTint or b._tint
            b.ico:SetVertexColor(tc[1], tc[2], tc[3], 1)
        else
            UI.SetColor(b.bg, hover and b._hoverBgCol or b._bgCol, hover and b._hoverBgAlpha or b._bgAlpha)
            b.border:SetColor(hover and b._hoverBorder or b._borderCol, hover and b._hoverBorderAlpha or b._borderAlpha)
            local tc = hover and b._hoverTint or b._tint
            b.ico:SetVertexColor(tc[1], tc[2], tc[3], 1)
        end
    end
    paint(false)

    function b:SetIcon(name)
        if self._iconName == name then return end
        self._iconName = name
        ns.Media.SetTex(self.ico, ns.Media.Icon(name))
    end
    function b:SetFrameless(fl)
        local nf = fl and true or false
        if self._frameless ~= nf then
            self._frameless = nf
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
    if onClick then b:SetScript("OnClick", function(self, btn) onClick(self, btn) end) end
    return b
end

function UI.ActionButton(parent, width, height, iconName, label, style, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.border = UI.Border(b, style == "ember" and COLOR.emberRim or COLOR.edge2, 1)

    -- Separate addon-TRILINEAR vector texture vs Blizzard full-color icon texture (never swap filter modes)
    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    b.ico:SetSize(12, 12)
    ns.Media.SetTex(b.ico, ns.Media.Icon(iconName))

    b.itemIco = UI.ItemIcon(b, height <= 24 and 15 or 16)
    b.itemIco:Hide()
    b.itemIco.keyline:Hide()

    b.label = UI.Text(b, 13, COLOR.text, "strong")
    b.label:SetText(label or "")

    b.valFs = UI.Text(b, 13, COLOR.gold, "num")
    b.valFs:SetJustifyH("RIGHT")
    b.valFs:Hide()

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
        b.valFs:Hide()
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
            b.label:SetTextColor(COLOR.textDim[1], COLOR.textDim[2], COLOR.textDim[3], 1)
            if b._splitVal then
                b.valFs:SetTextColor(COLOR.textDim[1], COLOR.textDim[2], COLOR.textDim[3], 1)
            end
            if b._useItemIco then
                b.itemIco:SetVertexColor(1, 1, 1, 1)
                b.itemIco:SetAlpha(0.50)
                b.itemIco.keyline:SetAlpha(0.50)
            else
                b.ico:SetVertexColor(COLOR.textDim[1], COLOR.textDim[2], COLOR.textDim[3], 1)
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
        self.itemIco:Hide()
        self.itemIco.keyline:Hide()
        self.ico:Show()
        if newIcon and self._iconName ~= newIcon then
            self._iconName = newIcon
            ns.Media.SetTex(self.ico, ns.Media.Icon(newIcon))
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
        self.itemIco:SetSize(sz, sz)
        ns.Media.SetTex(self.itemIco, blizzTex)
        self.itemIco:SetVertexColor(1, 1, 1, 1)
        self.itemIco:Show()
        self.itemIco.keyline:Show()
        self.ico:Hide()
        if newLabel ~= nil then
            self._labelText = newLabel
            self.label:SetText(newLabel)
        end
        if self._splitVal then
            self.valFs:SetText(self._splitVal)
            local fsSz = (ns.PlainNum(bh) and bh <= 24) and 12 or 13
            ns.Media.SetFont(self.label, fsSz, "strong")
            ns.Media.SetFont(self.valFs, fsSz, "num")
        end
        paint(self._hovered)
        layoutContent()
        return true
    end
    function b:SetFrameless(fl)
        local nf = fl and true or false
        if self._frameless ~= nf then
            self._frameless = nf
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

function UI.Button(parent, width, height, label, style, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width, height)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    local border = UI.Border(btn, style == "ember" and COLOR.emberRim or (style == "emerald" and COLOR.ok or COLOR.edge2), 1)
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
            UI.SetColor(bg, hover and COLOR.emberHover or COLOR.emberSol, 1)
            border:SetColor(COLOR.emberRim, 1)
            fs:SetTextColor(1, 1, 1, 1)
        elseif btn._style == "emerald" then
            UI.SetColor(bg, hover and EMERALD_HOVER or EMERALD_BG, 1)
            border:SetColor(hover and COLOR.okText or COLOR.ok, 0.90)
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

-- The family's red switch (32x18) used by UI.Toggle and Prices priority rows.
function UI.Switch(parent, getVal, setVal)
    local sw = CreateFrame("Button", nil, parent)
    sw:SetSize(32, 18)
    local bg = sw:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(sw)
    local border = UI.Border(sw, COLOR.edge2, 1)
    local knob = sw:CreateTexture(nil, "ARTWORK")
    knob:SetSize(12, 12)

    sw._hovered = false
    sw._disabled = false
    sw._unavailable = false

    local function sync()
        local on = getVal() and true or false
        if sw._syncInit and sw._syncOn == on and sw._syncDis == sw._disabled
            and sw._syncUnavail == sw._unavailable and sw._syncHov == sw._hovered then
            return
        end
        sw._syncInit = true
        sw._syncOn, sw._syncDis, sw._syncUnavail, sw._syncHov = on, sw._disabled, sw._unavailable, sw._hovered
        sw:SetAlpha(sw._disabled and 0.42 or 1)
        if sw._unavailable then
            UI.SetColor(bg, COLOR.void, 0.72)
            border:SetColor(COLOR.edge2, 0.50)
            knob:ClearAllPoints()
            knob:SetPoint("LEFT", sw, "LEFT", 3, 0)
            UI.SetColor(knob, COLOR.textDim, 0.85)
            return
        end
        if on then
            UI.SetColor(bg, sw._hovered and COLOR.emberHover or COLOR.emberSol, 1)
            border:SetColor(sw._hovered and COLOR.emberRim or COLOR.ember, 0.90)
            knob:ClearAllPoints()
            knob:SetPoint("RIGHT", sw, "RIGHT", -3, 0)
            UI.SetColor(knob, COLOR.white, 1)
        else
            UI.SetColor(bg, COLOR.void, 1)
            border:SetColor(sw._hovered and COLOR.text3 or COLOR.edge2, 0.95)
            knob:ClearAllPoints()
            knob:SetPoint("LEFT", sw, "LEFT", 3, 0)
            UI.SetColor(knob, sw._hovered and COLOR.text or COLOR.text3, 1)
        end
    end

    local function flip()
        if sw._disabled then return end
        setVal(not getVal())
        sync()
    end

    sw:SetScript("OnClick", flip)
    sw:SetScript("OnEnter", function() sw._hovered = true; sync() end)
    sw:SetScript("OnLeave", function() sw._hovered = false; sync() end)
    function sw:Sync() sync() end
    function sw:SetHovered(h) self._hovered = h and true or false; sync() end
    function sw:SetSoftDisabled(dis) self._disabled = dis and true or false; sync() end
    function sw:SetUnavailable(unavail) self._unavailable = unavail and true or false; sync() end
    sync()
    return sw
end

-- Sizes shared by every page of the window, as in HIVE Guild Tools and HIVE Combat.
UI.ROW_H, UI.BOX_PAD = 34, 12

-- Small spaced caps over a box: HIVE's own words only.
function UI.Caption(parent, text, color)
    local fs = UI.Text(parent, 12, color or COLOR.text3, "section")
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
    UI.Slab(box, COLOR.night, 1, COLOR.edge)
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
            UI.SetColor(line, COLOR.edge, 0.70)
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

-- The same frame around content that is placed freely: from `top` units below the parent's upper edge.
function UI.Panel(parent, top)
    local px, y = UI.Pixel(parent), -(top or 0)
    local bg = parent:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetPoint("TOPLEFT", 0, y)
    bg:SetPoint("BOTTOMRIGHT", 0, 0)
    UI.SetColor(bg, COLOR.night, 1)
    local function edge(a, ax, ay, b, bx, by, w, h)
        local t = parent:CreateTexture(nil, "BORDER")
        t:SetPoint(a, ax, ay)
        t:SetPoint(b, bx, by)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        UI.SetColor(t, COLOR.edge, 1)
    end
    edge("TOPLEFT", 0, y, "TOPRIGHT", 0, y, nil, px)
    edge("BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0, nil, px)
    edge("TOPLEFT", 0, y, "BOTTOMLEFT", 0, 0, px)
    edge("TOPRIGHT", 0, y, "BOTTOMRIGHT", 0, 0, px)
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

    local noteFs = UI.Hint(row, 12)
    noteFs:SetPoint("RIGHT", sw, "LEFT", -8, 0)
    noteFs:SetJustifyH("RIGHT")
    noteFs:Hide()
    row.noteFs = noteFs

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
        sw:SetSoftDisabled(dis)
        sw:SetHovered(hov)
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
            noteFs:SetText(norm)
            noteFs:Show()
            local nw = noteFs.GetStringWidth and noteFs:GetStringWidth() or (#norm * 6.5)
            lbl:SetWidth(math.max(80, width - INSET - math.ceil(nw) - 12))
        else
            noteFs:Hide()
            lbl:SetWidth(width - INSET)
        end
    end
    sync()
    return row
end

-- Segments are sized by their label width (never clipped), spare space is shared evenly.
-- One frame around them all; the chosen one stands free in it with a 2px red underline.
function UI.Segmented(parent, width, height, options, getVal, setVal)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height)
    UI.Slab(box, COLOR.void, 1, COLOR.edge)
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
            UI.SetColor(b.bg, active and COLOR.stone3 or COLOR.stone2, active and 1 or (isHov and 0.65 or 0))
            b.ul:SetShown(active)
            local tc = active and COLOR.white or (isHov and COLOR.text or COLOR.text2)
            b.fs:SetTextColor(tc[1], tc[2], tc[3], 1)
        end
    end

    local natural, total = {}, 0
    for i = 1, n do
        local opt = options[i]
        local b = CreateFrame("Button", nil, box)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetPoint("TOPLEFT", 2, -2)
        b.bg:SetPoint("BOTTOMRIGHT", -2, 2)
        b.ul = b:CreateTexture(nil, "ARTWORK")
        b.ul:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, 2)
        b.ul:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
        b.ul:SetHeight(2)
        UI.SetColor(b.ul, COLOR.ember, 1)
        b.ul:Hide()

        b.fs = UI.Text(b, height < 22 and 12 or 13, COLOR.text2, "strong")
        b.fs:SetText(opt.label)
        local extraDot = 0
        if opt.dotColor then
            local dot = b:CreateTexture(nil, "ARTWORK")
            dot:SetSize(6, 6)
            UI.SetColor(dot, opt.dotColor, 1)
            b.dot = dot
            extraDot = 10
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
        natural[i] = math.ceil(tw) + 14 + extraDot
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
        if b.dot then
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

function UI.Slider(parent, width, label, minV, maxV, step, fmtVal, getVal, setVal, defaultVal)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 38)

    local lbl = UI.Text(row, 13, COLOR.text, "body")
    lbl:SetPoint("TOPLEFT", 0, 0)
    lbl:SetText(label)

    local valFs = UI.Text(row, 13, COLOR.text, "num")
    valFs:SetPoint("TOPRIGHT", 0, 0)

    local sl = CreateFrame("Slider", nil, row)
    sl:EnableMouse(true)
    sl:SetPoint("TOPLEFT", 0, -18)
    sl:SetPoint("TOPRIGHT", 0, -18)
    sl:SetHeight(14)
    sl:SetOrientation("HORIZONTAL")
    sl:SetMinMaxValues(minV, maxV)
    if sl.SetValueStep then sl:SetValueStep(step) end
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end

    local track = sl:CreateTexture(nil, "BACKGROUND")
    track:SetHeight(4)
    track:SetPoint("LEFT", sl, "LEFT", 0, 0)
    track:SetPoint("RIGHT", sl, "RIGHT", 0, 0)
    UI.SetColor(track, COLOR.void, 1)

    local trackTop = sl:CreateTexture(nil, "BACKGROUND", nil, 1)
    trackTop:SetHeight(1)
    trackTop:SetPoint("BOTTOMLEFT", track, "TOPLEFT", 0, 0)
    trackTop:SetPoint("BOTTOMRIGHT", track, "TOPRIGHT", 0, 0)
    UI.SetColor(trackTop, COLOR.edge, 0.85)

    local trackBot = sl:CreateTexture(nil, "BACKGROUND", nil, 1)
    trackBot:SetHeight(1)
    trackBot:SetPoint("TOPLEFT", track, "BOTTOMLEFT", 0, 0)
    trackBot:SetPoint("TOPRIGHT", track, "BOTTOMRIGHT", 0, 0)
    UI.SetColor(trackBot, COLOR.edge, 0.85)

    if defaultVal and maxV > minV then
        local dpct = math.max(0, math.min(1, (defaultVal - minV) / (maxV - minV)))
        local tick = sl:CreateTexture(nil, "BORDER")
        tick:SetSize(1, 8)
        tick:SetPoint("CENTER", track, "LEFT", math.floor(width * dpct + 0.5), 0)
        UI.SetColor(tick, COLOR.edge2, 1)
    end

    local fill = sl:CreateTexture(nil, "ARTWORK")
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    UI.SetColor(fill, COLOR.ember, 1)

    local thumb = sl:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 14)
    UI.SetColor(thumb, COLOR.white, 1)
    if sl.SetThumbTexture then sl:SetThumbTexture(thumb) end

    local updating = false
    row._disabled = false
    row._hovered = false
    row._overrideText = nil

    local function paintChrome()
        row:SetAlpha(row._disabled and 0.42 or 1)
        sl:EnableMouse(not row._disabled)
        if row._disabled then
            UI.SetColor(fill, COLOR.edge2, 1)
            valFs:SetTextColor(COLOR.textDim[1], COLOR.textDim[2], COLOR.textDim[3], 1)
        else
            UI.SetColor(fill, row._hovered and COLOR.emberRim or COLOR.ember, 1)
            local vc = row._hovered and COLOR.white or COLOR.text2
            valFs:SetTextColor(vc[1], vc[2], vc[3], 1)
        end
    end

    local function paintFill(v)
        local pct = (maxV > minV) and ((v - minV) / (maxV - minV)) or 0
        pct = math.max(0, math.min(1, pct))
        fill:SetWidth(math.max(1, width * pct))
        if row._disabled and row._overrideText then
            valFs:SetText(row._overrideText)
        else
            valFs:SetText(fmtVal and fmtVal(v) or tostring(v))
        end
    end

    local lastV, lastDis, lastHov, lastOvr = nil, nil, nil, nil
    local syncInit = false

    sl:SetScript("OnEnter", function() row._hovered = true; lastHov = true; paintChrome() end)
    sl:SetScript("OnLeave", function() row._hovered = false; lastHov = false; paintChrome() end)
    sl:SetScript("OnValueChanged", function(_, v)
        if updating or row._disabled then return end
        local snapped = math.floor((v - minV) / step + 0.5) * step + minV
        snapped = math.max(minV, math.min(maxV, snapped))
        lastV = snapped
        paintFill(snapped)
        setVal(snapped)
    end)

    function row:Sync()
        local v = getVal()
        local dis, hov, ovr = self._disabled, self._hovered, self._overrideText
        if syncInit and v == lastV and dis == lastDis and hov == lastHov and ovr == lastOvr then
            return
        end
        syncInit = true
        local needVal = (v ~= lastV) or (dis ~= lastDis) or (ovr ~= lastOvr)
        local needChrome = (dis ~= lastDis) or (hov ~= lastHov) or (lastDis == nil)
        lastV, lastDis, lastHov, lastOvr = v, dis, hov, ovr
        updating = true
        if needVal then
            sl:SetValue(v)
            paintFill(v)
        end
        if needChrome then
            paintChrome()
        end
        updating = false
    end
    function row:SetSoftDisabled(dis, overrideText)
        local nd = dis and true or false
        if self._disabled == nd and self._overrideText == overrideText then return end
        self._disabled = nd
        self._overrideText = overrideText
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
    UI.TipRow(tip, L.GOLD_COINS, ns.FormatCoins(stats.rawCopper))
    UI.TipRow(tip, L.GOLD_SALES, ns.FormatCoins(stats.salesCopper))
    if stats.unvaluedSalesCopper > 0 then
        local c = COLOR.amber
        tip:AddLine(L.GOLD_EXCLUDED:format(ns.FormatCoins(stats.unvaluedSalesCopper)), c[1], c[2], c[3], true)
    end
    UI.TipSpacer(tip)
    local mark = stats.ahEstCopper > 0 and "*" or ""
    UI.TipRow(tip, L.GOLD_UNSOLD, ns.FormatCoins(stats.unsoldCopper) .. mark, COLOR.text2, COLOR.goldCoin)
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
