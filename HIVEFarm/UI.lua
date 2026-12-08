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
    text2    = { 0.706, 0.733, 0.776 }, -- #b4bbc6
    text3    = { 0.580, 0.616, 0.675 }, -- #949dac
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

function UI.Text(parent, size, color, isNum, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    ns.Media.SetFont(fs, size or 13, isNum, flags)
    local c = color or COLOR.text
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.85)
    return fs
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
    local border = UI.Border(btn, style == "ember" and COLOR.emberRim or COLOR.edge2, 1)
    local fs = UI.Text(btn, 12, COLOR.text, false)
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

function UI.Toggle(parent, width, label, subtext, getVal, setVal)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, subtext and 42 or 24)

    local sw = CreateFrame("Button", nil, row)
    sw:SetSize(34, 18)
    sw:SetPoint("RIGHT", 0, 0)

    local lbl = UI.Text(row, 12, COLOR.text)
    lbl:SetPoint("TOPLEFT", 0, -2)
    lbl:SetPoint("RIGHT", sw, "LEFT", -10, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    lbl:SetText(label)
    if subtext then
        local sub = UI.Text(row, 11, COLOR.text3)
        sub:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -2)
        sub:SetPoint("RIGHT", sw, "LEFT", -10, 0)
        sub:SetJustifyH("LEFT")
        sub:SetWordWrap(true)
        sub:SetText(subtext)
        row.sub = sub
    end
    local bg = sw:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(sw)
    local border = UI.Border(sw, COLOR.edge2, 1)
    local knob = sw:CreateTexture(nil, "ARTWORK")
    knob:SetSize(12, 12)

    local function sync()
        local on = getVal() and true or false
        UI.SetColor(bg, on and COLOR.ember or COLOR.stone2, 1)
        border:SetColor(on and COLOR.emberRim or COLOR.edge2, 1)
        knob:ClearAllPoints()
        if on then
            knob:SetPoint("RIGHT", sw, "RIGHT", -3, 0)
            UI.SetColor(knob, COLOR.white, 1)
        else
            knob:SetPoint("LEFT", sw, "LEFT", 3, 0)
            UI.SetColor(knob, COLOR.text2, 1)
        end
    end
    sw:SetScript("OnClick", function()
        setVal(not getVal())
        sync()
    end)
    row.Sync = sync
    sync()
    return row
end

function UI.Segmented(parent, width, height, options, getVal, setVal)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height)
    UI.Slab(box, COLOR.void, 1, COLOR.edge2)
    local buttons = {}
    local n = #options
    local segW = math.floor(width / math.max(1, n))

    local function sync()
        local cur = getVal()
        for i = 1, n do
            local b = buttons[i]
            local active = (options[i].value == cur)
            UI.SetColor(b.bg, active and COLOR.emberSol or COLOR.void, active and 1 or 0)
            if active then
                b.fs:SetTextColor(1, 1, 1, 1)
            else
                b.fs:SetTextColor(COLOR.text2[1], COLOR.text2[2], COLOR.text2[3], 1)
            end
        end
    end

    for i = 1, n do
        local opt = options[i]
        local b = CreateFrame("Button", nil, box)
        b:SetSize(i == n and (width - segW * (n - 1)) or segW, height - 2)
        b:SetPoint("LEFT", box, "LEFT", (i - 1) * segW + (i == 1 and 1 or 0), 0)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints(b)
        b.fs = UI.Text(b, 12, COLOR.text2)
        b.fs:SetPoint("CENTER", 0, 0)
        b.fs:SetText(opt.label)
        b:SetScript("OnClick", function()
            setVal(opt.value)
            sync()
        end)
        buttons[i] = b
    end
    box.Sync = sync
    sync()
    return box
end

function UI.Slider(parent, width, label, minV, maxV, step, fmtVal, getVal, setVal)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 38)

    local lbl = UI.Text(row, 12, COLOR.text2)
    lbl:SetPoint("TOPLEFT", 0, 0)
    lbl:SetText(label)

    local valFs = UI.Text(row, 12, COLOR.text, true)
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

function UI.MakeDraggable(frame, isLockedFn, onMoved)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if isLockedFn and isLockedFn() then return end
        if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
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
