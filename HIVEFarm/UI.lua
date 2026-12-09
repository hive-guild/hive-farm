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
    key      = { 0.000, 0.000, 0.000 }, -- #000000
    text     = { 0.933, 0.941, 0.953 }, -- #eef0f3
    text2    = { 0.745, 0.773, 0.816 }, -- #bec5d0 (crisp readability on obsidian)
    text3    = { 0.635, 0.675, 0.733 }, -- #a2acbb (lifted for clean 12px legibility)
    ember    = { 0.941, 0.176, 0.294 }, -- #f02d4b
    emberSol = { 0.784, 0.102, 0.224 }, -- #c81a39
    emberRim = { 1.000, 0.420, 0.478 }, -- #ff6b7a
    gold     = { 1.000, 0.812, 0.329 }, -- #ffcf54
    goldCoin = { 0.914, 0.725, 0.286 }, -- #e9b949
    ok       = { 0.227, 0.816, 0.471 }, -- #3ad078
    okText   = { 0.620, 0.945, 0.755 }, -- #9ef1c1
    amber    = { 0.961, 0.620, 0.141 }, -- #f59e24
    sky      = { 0.302, 0.639, 1.000 }, -- #4da3ff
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

function UI.QualityColor(q)
    if C_Item and C_Item.GetItemQualityColor and type(q) == "number" then
        local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q)
        if ok and ns.PlainNum(r) and ns.PlainNum(g) and ns.PlainNum(b) then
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

function UI.SetFloatingLegibility(fs, floating, size, style)
    if not fs then return end
    if floating then
        ns.Media.SetFont(fs, math.max(12, size or 13), style, "OUTLINE")
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.9)
    else
        ns.Media.SetFont(fs, math.max(12, size or 13), style, "")
        fs:SetShadowOffset(0, 0)
    end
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

    function k:SetShown(shown)
        self.top:SetShown(shown)
        self.bottom:SetShown(shown)
        self.left:SetShown(shown)
        self.right:SetShown(shown)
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
    local icoSz = math.max(12, math.floor(size * (ghost and 0.60 or 0.56) + 0.5))
    b.ico:SetSize(icoSz, icoSz)
    b.ico:SetPoint("CENTER", 0, 0)
    ns.Media.SetTex(b.ico, ns.Media.Icon(iconName))

    b._ghost = ghost and true or false
    b._tint = tint or COLOR.text2
    b._hoverTint = hoverTint or COLOR.white
    b._borderCol = COLOR.edge
    b._borderAlpha = ghost and 0 or 0.75
    b._hoverBorder = COLOR.edge2
    b._hoverBorderAlpha = ghost and 0.45 or 0.95
    b._bgCol = COLOR.stone2
    b._bgAlpha = ghost and 0 or 0.78
    b._hoverBgCol = COLOR.stone3
    b._hoverBgAlpha = ghost and 0.80 or 0.96
    b._disabled = false

    local function paint(hover)
        if b._disabled then
            UI.SetColor(b.bg, COLOR.void, b._ghost and 0 or 0.55)
            b.border:SetColor(COLOR.edge, b._ghost and 0 or 0.45)
            b.ico:SetVertexColor(COLOR.text3[1], COLOR.text3[2], COLOR.text3[3], 0.38)
        else
            UI.SetColor(b.bg, hover and b._hoverBgCol or b._bgCol, hover and b._hoverBgAlpha or b._bgAlpha)
            b.border:SetColor(hover and b._hoverBorder or b._borderCol, hover and b._hoverBorderAlpha or b._borderAlpha)
            local tc = hover and b._hoverTint or b._tint
            b.ico:SetVertexColor(tc[1], tc[2], tc[3], 1)
        end
    end
    paint(false)

    function b:SetIcon(name) ns.Media.SetTex(self.ico, ns.Media.Icon(name)) end
    function b:SetPalette(bgCol, bgAlpha, borderCol, hoverBorder, icoCol, hoverIco, borderAlpha)
        self._bgCol = bgCol or COLOR.stone2
        self._bgAlpha = bgAlpha ~= nil and bgAlpha or (self._ghost and 0 or 0.78)
        self._borderCol = borderCol or COLOR.edge
        self._borderAlpha = borderAlpha ~= nil and borderAlpha or (self._ghost and 0 or 0.75)
        self._hoverBorder = hoverBorder or COLOR.edge2
        self._tint = icoCol or COLOR.text2
        self._hoverTint = hoverIco or COLOR.white
        paint(false)
    end
    function b:SetSoftDisabled(dis)
        self._disabled = dis and true or false
        paint(false)
    end
    b:SetScript("OnEnter", function() paint(true) end)
    b:SetScript("OnLeave", function() paint(false) end)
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

    b.content = CreateFrame("Frame", nil, b)
    b.content:SetSize(width - 8, height)
    b.content:SetPoint("CENTER", 0, 0)

    b.ico = UI.Unsnap(b.content:CreateTexture(nil, "ARTWORK"))
    b.ico:SetSize(13, 13)
    ns.Media.SetTex(b.ico, ns.Media.Icon(iconName))

    b.label = UI.Text(b.content, 13, COLOR.text, "strong")
    b.label:SetText(label or "")

    local function layoutContent()
        local rawW = b.label.GetStringWidth and b.label:GetStringWidth() or 0
        local txt = b.label.GetText and b.label:GetText() or ""
        local estW = (rawW and rawW > 0) and rawW or (#txt * 6.5)
        local tw = math.max(18, math.ceil(estW))
        local bw = (b.GetWidth and b:GetWidth()) or width
        if not ns.PlainNum(bw) or bw <= 0 then bw = width end
        local total = 13 + 6 + tw
        local startX = math.max(6, math.floor((bw - total) / 2))
        b.ico:ClearAllPoints()
        b.ico:SetPoint("LEFT", b, "LEFT", startX, 0)
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT", b.ico, "RIGHT", 6, 0)
    end

    b._bgCol = style == "ember" and COLOR.emberSol or COLOR.stone2
    b._hoverBg = style == "ember" and COLOR.ember or COLOR.stone3
    b._borderCol = style == "ember" and COLOR.emberRim or COLOR.edge
    b._borderAlpha = style == "ember" and 0.95 or 0.80
    b._hoverBorder = style == "ember" and COLOR.emberRim or COLOR.edge2
    b._textCol = style == "ember" and COLOR.white or COLOR.text
    b._icoCol = nil
    b._disabled = false

    local function paint(hover)
        if b._disabled then
            UI.SetColor(b.bg, COLOR.void, 0.72)
            b.border:SetColor(COLOR.edge, 0.55)
            b.label:SetTextColor(COLOR.text3[1], COLOR.text3[2], COLOR.text3[3], 0.50)
            b.ico:SetVertexColor(COLOR.text3[1], COLOR.text3[2], COLOR.text3[3], 0.50)
        else
            UI.SetColor(b.bg, hover and b._hoverBg or b._bgCol, 1)
            b.border:SetColor(hover and b._hoverBorder or b._borderCol, hover and 0.95 or b._borderAlpha)
            local tc = hover and COLOR.white or b._textCol
            local ic = hover and COLOR.white or (b._icoCol or b._textCol)
            b.label:SetTextColor(tc[1], tc[2], tc[3], 1)
            b.ico:SetVertexColor(ic[1], ic[2], ic[3], 1)
        end
    end

    function b:SetAction(newIcon, newLabel)
        if newIcon then ns.Media.SetTex(self.ico, ns.Media.Icon(newIcon)) end
        if newLabel ~= nil then self.label:SetText(newLabel) end
        layoutContent()
    end
    function b:SetPalette(bgCol, hoverBg, borderCol, hoverBorder, textCol, icoCol, borderAlpha)
        self._bgCol = bgCol or COLOR.stone2
        self._hoverBg = hoverBg or COLOR.stone3
        self._borderCol = borderCol or COLOR.edge
        self._borderAlpha = borderAlpha ~= nil and borderAlpha or 0.80
        self._hoverBorder = hoverBorder or COLOR.edge2
        self._textCol = textCol or COLOR.text
        self._icoCol = icoCol
        paint(false)
    end
    function b:SetSoftDisabled(dis)
        self._disabled = dis and true or false
        paint(false)
    end

    layoutContent()
    paint(false)
    b:SetScript("OnEnter", function() paint(true) end)
    b:SetScript("OnLeave", function() paint(false) end)
    if onClick then b:SetScript("OnClick", function(self, btn) onClick(self, btn) end) end
    return b
end

function UI.Border(parent, color, alpha, thickness)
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
    b.top:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    b.top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    b.top:SetHeight(px)

    b.bottom = edge()
    b.bottom:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    b.bottom:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    b.bottom:SetHeight(px)

    b.left = edge()
    b.left:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    b.left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    b.left:SetWidth(px)

    b.right = edge()
    b.right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    b.right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    b.right:SetWidth(px)

    function b:SetColor(col, al)
        local na = al ~= nil and al or a
        self.top:SetColorTexture(col[1], col[2], col[3], na)
        self.bottom:SetColorTexture(col[1], col[2], col[3], na)
        self.left:SetColorTexture(col[1], col[2], col[3], na)
        self.right:SetColorTexture(col[1], col[2], col[3], na)
    end
    function b:SetShown(shown)
        self.top:SetShown(shown)
        self.bottom:SetShown(shown)
        self.left:SetShown(shown)
        self.right:SetShown(shown)
    end
    return b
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

    local function paint(hover)
        if btn._disabled then
            UI.SetColor(bg, { 0.14, 0.08, 0.10 }, 0.95)
            border:SetColor({ 0.35, 0.14, 0.19 }, 1)
            fs:SetTextColor(1.0, 0.62, 0.66, 0.85)
        elseif btn._style == "ember" then
            UI.SetColor(bg, hover and COLOR.ember or COLOR.emberSol, 1)
            border:SetColor(COLOR.emberRim, 1)
            fs:SetTextColor(1, 1, 1, 1)
        elseif btn._style == "emerald" then
            UI.SetColor(bg, hover and { 0.13, 0.33, 0.22 } or { 0.09, 0.24, 0.16 }, 1)
            border:SetColor(hover and COLOR.okText or COLOR.ok, 0.90)
            local tc = hover and COLOR.white or COLOR.okText
            fs:SetTextColor(tc[1], tc[2], tc[3], 1)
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
    function btn:SetLabel(txt) fs:SetText(txt or "") end
    function btn:SetSoftDisabled(dis)
        self._disabled = dis and true or false
        paint(false)
    end
    btn:SetScript("OnEnter", function() paint(true) end)
    btn:SetScript("OnLeave", function() paint(false) end)
    if onClick then
        btn:SetScript("OnClick", function(self, mouseBtn) onClick(self, mouseBtn) end)
    end
    return btn
end

-- Switch row: the whole row is clickable; label + optional wrapped subtext never overlap
-- (label is top-anchored with an explicit right inset instead of a vertically-centering RIGHT anchor).
function UI.Toggle(parent, width, label, subtext, getVal, setVal)
    local SW_W, SW_H, INSET = 32, 16, 46
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, subtext and 44 or 24)

    local sw = CreateFrame("Button", nil, row)
    sw:SetSize(SW_W, SW_H)
    if subtext then
        sw:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -1)
    else
        sw:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    end

    local lbl = UI.Text(row, 13, COLOR.text, "strong")
    if subtext then
        lbl:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    else
        lbl:SetPoint("LEFT", row, "LEFT", 0, 0)
    end
    lbl:SetWidth(width - INSET)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    lbl:SetText(label)
    row.label = lbl
    if subtext then
        local sub = UI.Text(row, 12, COLOR.text3, "body")
        sub:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -3)
        sub:SetWidth(width - INSET)
        sub:SetJustifyH("LEFT")
        if sub.SetJustifyV then sub:SetJustifyV("TOP") end
        sub:SetWordWrap(true)
        sub:SetText(subtext)
        row.sub = sub
    end
    local bg = sw:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(sw)
    local border = UI.Border(sw, COLOR.edge2, 1)
    local knob = sw:CreateTexture(nil, "ARTWORK")
    knob:SetSize(10, 10)

    local hovered = false
    local function sync()
        local on = getVal() and true or false
        UI.SetColor(bg, on and COLOR.emberSol or COLOR.void, 1)
        border:SetColor(on and COLOR.emberRim or (hovered and COLOR.text3 or COLOR.edge2), 1)
        knob:ClearAllPoints()
        if on then
            knob:SetPoint("RIGHT", sw, "RIGHT", -3, 0)
            UI.SetColor(knob, COLOR.white, 1)
        else
            knob:SetPoint("LEFT", sw, "LEFT", 3, 0)
            UI.SetColor(knob, hovered and COLOR.text2 or COLOR.text3, 1)
        end
        local lc = hovered and COLOR.white or COLOR.text
        lbl:SetTextColor(lc[1], lc[2], lc[3], 1)
    end
    local function flip()
        setVal(not getVal())
        sync()
    end
    local function enter() hovered = true; sync() end
    local function leave() hovered = false; sync() end
    sw:SetScript("OnClick", flip)
    row:SetScript("OnClick", flip)
    sw:SetScript("OnEnter", enter)
    sw:SetScript("OnLeave", leave)
    row:SetScript("OnEnter", enter)
    row:SetScript("OnLeave", leave)
    row.Sync = sync
    sync()
    return row
end

-- Segments are sized by their label width (never clipped), spare space is shared evenly.
function UI.Segmented(parent, width, height, options, getVal, setVal)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height)
    UI.Slab(box, COLOR.void, 1, COLOR.edge2)
    local buttons = {}
    local n = #options
    local inner = width - 2

    local function sync()
        local cur = getVal()
        for i = 1, n do
            local b = buttons[i]
            local active = (options[i].value == cur)
            UI.SetColor(b.bg, active and COLOR.emberSol or COLOR.void, active and 1 or 0)
            local tc = active and COLOR.white or (b._hover and COLOR.text or COLOR.text2)
            b.fs:SetTextColor(tc[1], tc[2], tc[3], 1)
            if b.div then b.div:SetShown(i > 1 and not active and options[i - 1].value ~= cur) end
        end
    end

    local natural, total = {}, 0
    for i = 1, n do
        local opt = options[i]
        local b = CreateFrame("Button", nil, box)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints(b)
        b.fs = UI.Text(b, 13, COLOR.text2, "strong")
        b.fs:SetPoint("CENTER", 0, 0)
        b.fs:SetText(opt.label)
        if i > 1 then
            b.div = b:CreateTexture(nil, "ARTWORK")
            b.div:SetPoint("LEFT", b, "LEFT", 0, 0)
            b.div:SetSize(1, math.max(8, height - 12))
            UI.SetColor(b.div, COLOR.edge, 0.9)
        end
        b:SetScript("OnClick", function()
            setVal(opt.value)
            sync()
        end)
        b:SetScript("OnEnter", function(self) self._hover = true; sync() end)
        b:SetScript("OnLeave", function(self) self._hover = false; sync() end)
        local tw = b.fs.GetStringWidth and b.fs:GetStringWidth() or 0
        if not ns.PlainNum(tw) or tw <= 0 then tw = #tostring(opt.label or "") * 7 end
        natural[i] = math.ceil(tw) + 16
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
        x = x + w
    end
    box.Sync = sync
    sync()
    return box
end

function UI.Slider(parent, width, label, minV, maxV, step, fmtVal, getVal, setVal)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 38)

    local lbl = UI.Text(row, 13, COLOR.text2, "strong")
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
    UI.SetColor(track, COLOR.stone3, 1)

    local fill = sl:CreateTexture(nil, "ARTWORK")
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    UI.SetColor(fill, COLOR.ember, 1)

    local thumb = sl:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 14)
    UI.SetColor(thumb, COLOR.white, 1)
    if sl.SetThumbTexture then sl:SetThumbTexture(thumb) end

    local updating = false
    local function paintFill(v)
        local pct = (maxV > minV) and ((v - minV) / (maxV - minV)) or 0
        pct = math.max(0, math.min(1, pct))
        fill:SetWidth(math.max(1, width * pct))
        valFs:SetText(fmtVal and fmtVal(v) or tostring(v))
    end

    sl:SetScript("OnValueChanged", function(_, v)
        if updating then return end
        local snapped = math.floor((v - minV) / step + 0.5) * step + minV
        snapped = math.max(minV, math.min(maxV, snapped))
        paintFill(snapped)
        setVal(snapped)
    end)

    function row:Sync()
        updating = true
        local v = getVal()
        sl:SetValue(v)
        paintFill(v)
        updating = false
    end
    row:Sync()
    return row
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
