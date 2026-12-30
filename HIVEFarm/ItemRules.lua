-- ItemRules.lua: Sleek HIVE obsidian right-click pricing popover & saved item rules manager.
-- Zero frames created at load time; builds lazily on first use. Combat- & taint-safe (no UIDropDownMenu).
local _, ns = ...

local ItemRules = {}
ns.ItemRules = ItemRules

local popover, catcher, manager
local escSwapped, escInserted = false, false

-- Share the UISpecialFrames slot with HIVEFarmWindow while the popover is open
-- so pressing ESC dismisses only the popover without closing the main window.
local function syncEscapeSlot(open)
    if type(UISpecialFrames) ~= "table" then return end
    if open then
        if escSwapped or escInserted then return end
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "HIVEFarmWindow" then
                rawset(UISpecialFrames, i, "HIVEFarmItemPriceMenu")
                escSwapped = true
                return
            end
        end
        table.insert(UISpecialFrames, "HIVEFarmItemPriceMenu")
        escInserted = true
    else
        if escSwapped then
            for i = 1, #UISpecialFrames do
                if UISpecialFrames[i] == "HIVEFarmItemPriceMenu" then
                    rawset(UISpecialFrames, i, "HIVEFarmWindow")
                    break
                end
            end
            escSwapped = false
        elseif escInserted then
            for i = #UISpecialFrames, 1, -1 do
                if UISpecialFrames[i] == "HIVEFarmItemPriceMenu" then
                    table.remove(UISpecialFrames, i)
                    break
                end
            end
            escInserted = false
        end
    end
end

local function hideTip()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

local inCombat = ns.UI.InputLocked

function ItemRules.FormatChip(rule)
    if rule then return ns.UI.RuleLabel(rule.mode, rule.sell, rule.copper) end
end

local function resolveRuleTarget(target)
    if not target then return nil end
    local id = target.id
    if not ns.PlainNum(id) and ns.PlainStr(target.link) then
        id = tonumber(target.link:match("item:(%d+)"))
    end
    if not ns.PlainNum(id) or id <= 0 then return nil end
    local link = target.link
    local meta = ns.Prices.GetItemMeta(link, id)
    local key = target.key or ns.Tracker.ItemKey(link or (meta and meta.link), id)
    local variant = target.entry and target.entry.variantKey or key
    local display = ns.Prices.RuleDisplayMeta(meta, id, variant)
    local name = (display and display.name) or target.name or ((ns.L and ns.L.RULE_ITEM or "Item") .. " #" .. tostring(id))
    local quality = (display and display.quality) or target.quality or 1
    local icon = (display and display.icon) or target.icon or 134400
    local sellPrice = (meta and meta.sellPrice) or target.vendorPrice or target.sellPrice or 0
    local bindType = meta and meta.bindType or 0
    local classID = meta and meta.classID or nil
    local equipment = classID == 2 or classID == 4
    local ambiguous = target.ambiguousVariant == true
    if not ambiguous and equipment and ns.PlainStr(link)
        and ns.Tracker and ns.Tracker.HasGearVariant and not ns.Tracker.HasGearVariant(link) then
        ambiguous = true
    end
    local canSellRule = not ambiguous and ns.Prices.CanUseSellRule({
        id = id, sellPrice = sellPrice, quality = quality, bindType = bindType, classID = classID,
    }, id)
    local isBound = bindType == 1 or bindType == 4
    return {
        id = id,
        key = key,
        link = link or (display and display.link),
        name = name,
        quality = quality,
        icon = icon,
        sellPrice = sellPrice,
        bindType = bindType,
        ambiguous = ambiguous,
        canSellRule = canSellRule,
        isBound = isBound,
        entry = target.entry,
        session = target.session,
    }
end

local function makeRadioRow(parent, y, w, label, onClick)
    local UI, C = ns.UI, ns.UI.COLOR
    local r = CreateFrame("Button", nil, parent)
    r:SetSize(w, 28)
    r:SetPoint("TOPLEFT", 8, y)
    if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp") end

    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints(r)
    UI.SetColor(r.bg, C.stone2, 0)

    r.ring = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
    r.ring:SetSize(16, 16)
    r.ring:SetPoint("LEFT", 6, 0)
    ns.Media.SetIcon(r.ring, "radio")
    r.dot = UI.Disc(r, 6)
    r.dot:SetPoint("CENTER", r.ring, "CENTER", 0, 0)

    r.lbl = UI.Text(r, 13, C.text, "strong")
    r.lbl:SetPoint("LEFT", r.ring, "RIGHT", 7, 0)
    r.lbl:SetJustifyH("LEFT")
    r.lbl:SetWordWrap(false)
    r.lbl:SetText(label)

    r.val = UI.Text(r, 12, C.text3, "num")
    r.val:SetPoint("RIGHT", -10, 0)
    r.val:SetJustifyH("RIGHT")
    r.val:SetWordWrap(false)
    r.lbl:SetPoint("RIGHT", r.val, "LEFT", -8, 0)

    r._active = false
    r._disabled = false
    r._accent = C.gold
    r._hovered = false

    local function paint()
        r.dot:SetShown(r._active)
        if r._disabled then
            UI.SetColor(r.bg, C.stone2, 0)
            UI.Tint(r.ring, C.edge2)
            UI.Tint(r.dot, C.textDim)
            r.lbl:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
            r.val:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
        elseif r._active then
            UI.SetColor(r.bg, C.stone2, r._hovered and 0.98 or 0.80)
            UI.Tint(r.ring, r._accent)
            UI.Tint(r.dot, r._accent)
            r.lbl:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        else
            UI.SetColor(r.bg, C.stone2, r._hovered and 0.65 or 0)
            UI.Tint(r.ring, r._hovered and C.text2 or C.textDim)
            local tc = r._hovered and C.white or C.text
            r.lbl:SetTextColor(tc[1], tc[2], tc[3], 1)
        end
    end

    function r:SetState(active, disabled, accent, valTxt, valCol)
        self._active = active and true or false
        self._disabled = disabled and true or false
        self._accent = accent or C.gold
        self.val:SetText(valTxt or "")
        local vc = disabled and C.textDim or (valCol or C.text3)
        self.val:SetTextColor(vc[1], vc[2], vc[3], 1)
        paint()
    end

    r:SetScript("OnEnter", function(self) self._hovered = true; paint() end)
    r:SetScript("OnLeave", function(self) self._hovered = false; paint() end)
    r:SetScript("OnClick", function(self)
        if not self._disabled and onClick then onClick(self) end
    end)
    return r
end

local function makeFooterButton(parent, w, iconName, label, tint, hoverBg, onClick)
    local UI, C = ns.UI, ns.UI.COLOR
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 26)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    UI.SetColor(b.bg, hoverBg or C.stone2, 0)

    b.ico = UI.Unsnap(b:CreateTexture(nil, "ARTWORK"))
    b.ico:SetSize(12, 12)
    b.ico:SetPoint("LEFT", 10, 0)
    ns.Media.SetIcon(b.ico, iconName)
    b.ico:SetVertexColor(tint[1], tint[2], tint[3], 0.95)

    b.lbl = UI.Text(b, 12, tint, "strong")
    b.lbl:SetPoint("LEFT", b.ico, "RIGHT", 7, 0)
    b.lbl:SetPoint("RIGHT", -8, 0)
    b.lbl:SetJustifyH("LEFT")
    b.lbl:SetWordWrap(false)
    b.lbl:SetText(label)

    b._tint = tint
    b:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, hoverBg or C.stone2, 0.85)
        self.lbl:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        self.ico:SetVertexColor(C.white[1], C.white[2], C.white[3], 1)
    end)
    b:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, hoverBg or C.stone2, 0)
        self.lbl:SetTextColor(self._tint[1], self._tint[2], self._tint[3], 1)
        self.ico:SetVertexColor(self._tint[1], self._tint[2], self._tint[3], 0.95)
    end)
    b:SetScript("OnClick", function(self)
        if onClick then onClick(self) end
    end)
    return b
end

function ItemRules.HidePopover()
    if popover and popover:IsShown() then popover:Hide() end
    if catcher and catcher:IsShown() then catcher:Hide() end
end

ns.On("SESSION_RELEASED", function()
    if popover and popover._target and popover._target.session then ItemRules.HidePopover() end
end)

function ItemRules.HideHUDPopover()
    if popover and popover:IsShown() and popover._fromHUD then
        ItemRules.HidePopover()
    end
end

-- A loot row can change identity while the menu stays open. Do not apply a
-- choice to a replacement with the same key, even within the same session.
local function current(t)
    return t and (not t.session or (t.session == ns.db.session and t.session.items[t.key] == t.entry
        and t.entry and (t.entry.count or 0) > 0))
end

-- Project the part that can still change. Money from a sale is final.
local function customProjection(t, copper, L)
    local entry = t and t.entry
    local sold = entry and entry.soldCount or 0
    local count = (entry and entry.count or 1) - sold
    if count <= 0 then return L.RULE_SOLD end
    if copper == 0 then return L.RULE_MODE_IGNORE end
    local unit = ns.Prices.FormatInputMoney(copper)
    if count == 1 and sold == 0 then return "= " .. unit end
    local total = ns.Prices.FormatInputMoney(count * copper)
    local sum = count .. " × " .. unit .. " = " .. total
    if #sum > 33 then sum = "×" .. count .. " = " .. total end
    return sold > 0 and L.RULE_REMAINDER:format(sum) or sum
end

local function ensurePopover()
    if popover then return popover end
    if type(CreateFrame) ~= "function" then return nil end
    local UI, C, L = ns.UI, ns.UI.COLOR, ns.L
    local W = 312
    local ROW_W = W - 16

    catcher = CreateFrame("Button", "HIVEFarmItemPriceCatcher", UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(90)
    catcher:EnableMouse(true)
    catcher:Hide()
    catcher:SetScript("OnMouseDown", function() ItemRules.HidePopover() end)

    local p = CreateFrame("Frame", "HIVEFarmItemPriceMenu", UIParent)
    popover = p
    p:SetSize(W, 290)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetFrameLevel(100)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:Hide()
    UI.Slab(p, C.night, 1, C.edge2)
    UI.OuterKeyline(p, 0.92)

    UI.Sheen(p, 52)
    p.icon = UI.ItemIcon(p, 32)
    p.icon:SetPoint("TOPLEFT", 12, -12)

    p.closeBtn = UI.IconButton(p, 22, "close", C.text2, C.emberRim, function()
        ItemRules.HidePopover()
    end, true)
    p.closeBtn:SetPoint("TOPRIGHT", -8, -15)

    p.title = UI.Text(p, 14, C.text, "strong")
    p.title:SetPoint("LEFT", p.icon, "RIGHT", 10, 9)
    p.title:SetWidth(W - 90)
    p.title:SetJustifyH("LEFT")
    p.title:SetWordWrap(false)

    p.scope = UI.Text(p, 12, C.text3, "body")
    p.scope:SetPoint("LEFT", p.icon, "RIGHT", 10, -9)
    p.scope:SetText(L.RULE_UNIT_SCOPE)

    local headDiv = p:CreateTexture(nil, "ARTWORK")
    headDiv:SetPoint("TOPLEFT", 10, -55)
    headDiv:SetPoint("TOPRIGHT", -10, -55)
    headDiv:SetHeight(1)
    UI.SetColor(headDiv, C.edge, 0.65)

    p.ambigNote = UI.Hint(p, 12, C.amber)
    p.ambigNote:SetPoint("TOPLEFT", 12, -46)
    p.ambigNote:SetWidth(W - 24)
    p.ambigNote:SetJustifyH("LEFT")
    p.ambigNote:SetWordWrap(true)
    p.ambigNote:SetText(L.RULE_AMBIGUOUS_NOTE)
    p.ambigNote:Hide()

    local function applyRule(mode, copper, sell, keepOpen)
        local t = p._target
        if not t then return false end
        if not current(t) or inCombat() then
            ItemRules.HidePopover()
            return false
        end
        local ok, err = ns.Tracker.SetItemRule(t.key, t.id, mode, copper, sell, t.link)
        if ok and not keepOpen then
            ItemRules.HidePopover()
        elseif ok then
            p:Refresh()
        elseif err and ns.Print then
            local msg = err == "loading" and L.MSG_PRICE_RULE_LOADING
                or err == "bound" and L.MSG_PRICE_RULE_BOUND
                or err == "unsellable" and L.MSG_PRICE_RULE_UNSELLABLE
                or err == "ambiguous" and L.TIP_RULE_UNCLEAR
                or nil
            if msg then ns.Print(msg) end
        end
        return ok
    end

    p.optAuto = makeRadioRow(p, -46, ROW_W, L.RULE_MODE_AUTO, function()
        applyRule("auto")
    end)
    p.optMarket = makeRadioRow(p, -76, ROW_W, L.RULE_MODE_MARKET, function()
        applyRule("market")
    end)
    p.optVendor = makeRadioRow(p, -106, ROW_W, L.RULE_MODE_VENDOR, function()
        local cur = p._target and ns.Prices.GetItemRule(p._target.id, p._target.key)
        local keepSell = cur and cur.mode == "vendor" and cur.sell and p._target.canSellRule
        applyRule("vendor", nil, keepSell)
    end)

    -- Sub-row: Also offer at merchant (explicit opt-in for vendorOverrides auto-sell)
    p.sellRow = CreateFrame("Frame", nil, p)
    p.sellRow:SetSize(ROW_W, 24)
    p.sellRow:SetPoint("TOPLEFT", 8, -135)
    p.sellLbl = UI.Text(p.sellRow, 12, C.text2, "body")
    p.sellLbl:SetPoint("LEFT", 24, 0)
    p.sellLbl:SetWidth(ROW_W - 68)
    p.sellLbl:SetJustifyH("LEFT")
    p.sellLbl:SetWordWrap(false)
    p.sellLbl:SetText(L.RULE_ALSO_SELL)
    p.sellSwitch = UI.Switch(p.sellRow,
        function()
            local t = p._target
            if not t then return false end
            local r = ns.Prices.GetItemRule(t.id, t.key)
            return r ~= nil and r.mode == "vendor" and r.sell == true
        end,
        function(on)
            applyRule("vendor", nil, on, true)
        end)
    p.sellSwitch:SetPoint("RIGHT", -8, 0)

    -- Custom price section (header + inline EditBox + 0g Ignore + Apply)
    p.customBox = CreateFrame("Frame", nil, p)
    p.customBox:SetSize(ROW_W, 80)
    p.customBox:SetPoint("TOPLEFT", 8, -162)

    p.customChoice = CreateFrame("Button", nil, p.customBox)
    p.customChoice:SetSize(ROW_W, 25)
    p.customChoice:SetPoint("TOPLEFT", 0, 0)
    p.customRing = UI.Unsnap(p.customChoice:CreateTexture(nil, "ARTWORK"))
    p.customRing:SetSize(16, 16)
    p.customRing:SetPoint("LEFT", 6, 0)
    ns.Media.SetIcon(p.customRing, "radio")
    p.customDot = UI.Disc(p.customChoice, 6)
    p.customDot:SetPoint("CENTER", p.customRing, "CENTER", 0, 0)
    UI.Tint(p.customDot, C.sky)

    p.customLbl = UI.Text(p.customBox, 13, C.text, "strong")
    p.customLbl:SetPoint("LEFT", p.customRing, "RIGHT", 7, 0)
    p.customLbl:SetText(L.RULE_MODE_CUSTOM)

    p.customActiveVal = UI.Text(p.customBox, 12, C.sky, "num")
    p.customActiveVal:SetPoint("TOPRIGHT", -10, -7)

    local eb = UI.EditBox(p.customBox, "HIVEFarmCustomPriceInput")
    eb:SetSize(ROW_W - 192, 28)
    eb:SetPoint("TOPLEFT", 29, -28)
    if eb.SetMaxLetters then eb:SetMaxLetters(20) end
    if eb.SetTextInsets then eb:SetTextInsets(7, 7, 0, 0) end
    eb:SetJustifyH("LEFT")
    ns.Media.SetFont(eb, 13, "num")
    eb:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    local ebBg = eb:CreateTexture(nil, "BACKGROUND")
    ebBg:SetAllPoints(eb)
    UI.SetColor(ebBg, C.void, 0.96)
    local ebBorder = UI.Border(eb, C.edge2, 0.95)
    p.customChoice:SetScript("OnClick", function()
        if p._target and not p._target.ambiguous and not inCombat() then eb:SetFocus() end
    end)
    p.customInput = eb
    p.customBorder = ebBorder

    p.customPlaceholder = UI.Hint(eb, 12, C.textDim)
    p.customPlaceholder:SetPoint("LEFT", 7, 0)
    p.customPlaceholder:SetText(L.RULE_CUSTOM_PLACEHOLDER)

    p.customPreview = UI.Text(p.customBox, 12, C.text3, "body")
    p.customPreview:SetPoint("TOPLEFT", 29, -62)
    p.customPreview:SetWidth(ROW_W - 30)
    p.customPreview:SetJustifyH("LEFT")
    p.customPreview:SetWordWrap(false)

    local function syncCustomInput()
        local txt = eb.GetText and eb:GetText() or ""
        local empty = txt == ""
        local focused = eb.HasFocus and eb:HasFocus()
        p.customPlaceholder:SetShown(empty and not focused)
        local copper = not empty and ns.Prices.ParseMoney(txt) or nil
        local saved = p._savedPrice
        p.customActiveVal:SetShown(saved ~= nil and saved ~= copper)
        if empty then
            ebBorder:SetColor(focused and C.gold or C.edge2, 0.95)
            p.customPreview:SetText(L.RULE_CUSTOM_HINT)
            p.customPreview:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            p.applyBtn:SetSoftDisabled(true)
            return nil
        end
        if copper ~= nil then
            ebBorder:SetColor(focused and C.gold or C.edge2, 0.95)
            ns.Media.SetText(p.customPreview, customProjection(p._target, copper, L))
            local mc = copper == 0 and C.text2 or UI.MoneyColor(copper, true)
            p.customPreview:SetTextColor(mc[1], mc[2], mc[3], 1)
            p.applyBtn:SetSoftDisabled(copper == saved or (p._target and p._target.ambiguous))
            return copper
        end
        ebBorder:SetColor(C.emberRim, 0.95)
        p.customPreview:SetText(L.RULE_CUSTOM_INVALID)
        p.customPreview:SetTextColor(C.emberRim[1], C.emberRim[2], C.emberRim[3], 1)
        p.applyBtn:SetSoftDisabled(true)
        return nil
    end
    p.syncCustomInput = syncCustomInput

    local function commitCustom()
        local copper = syncCustomInput()
        if copper == nil or p.applyBtn._disabled then return end
        return applyRule("custom", copper, false)
    end

    p.zeroBtn = UI.Button(p.customBox, 78, 28, L.RULE_IGNORE_BTN, "stone", function()
        if p._target and p._target.ambiguous then return end
        applyRule("custom", 0, false)
    end)
    p.zeroBtn:SetPoint("LEFT", eb, "RIGHT", 6, 0)
    p.zeroBtn:HookScript("OnEnter", function(self)
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.RULE_ZERO_TIP_TITLE, C.gold)
        tip:AddLine(L.RULE_ZERO_TIP_BODY, C.text2[1], C.text2[2], C.text2[3], true)
        tip:Show()
    end)
    p.zeroBtn:HookScript("OnLeave", hideTip)

    p.applyBtn = UI.Button(p.customBox, 72, 28, L.RULE_APPLY, "gold", commitCustom)
    p.applyBtn:SetPoint("LEFT", p.zeroBtn, "RIGHT", 6, 0)

    eb:HookScript("OnEditFocusGained", syncCustomInput)
    eb:HookScript("OnEditFocusLost", syncCustomInput)
    eb:SetScript("OnTextChanged", function() syncCustomInput() end)
    eb:SetScript("OnEnterPressed", function(self)
        -- Only a typo keeps the keyboard. Otherwise movement keys would land in the field.
        if not commitCustom() and self:GetText() ~= "" and syncCustomInput() == nil then
            self:HighlightText()
        else
            self:ClearFocus()
        end
    end)
    eb:SetScript("OnEscapePressed", function(self)
        if self.ClearFocus then self:ClearFocus() end
        ItemRules.HidePopover()
    end)

    -- Session footer (divider + optional session-only toggle + Remove from session)
    p.footDiv = p:CreateTexture(nil, "ARTWORK")
    p.footDiv:SetSize(W - 20, 1)
    UI.SetColor(p.footDiv, C.edge, 0.55)

    p.sessionBtn = makeFooterButton(p, ROW_W, "coins", L.TIP_ACT_VENDOR_SESSION, C.text2, C.stone2, function()
        local t = p._target
        if not current(t) or not t.entry or inCombat() then
            ItemRules.HidePopover()
            return
        end
        ns.Tracker.ToggleForceVendorItem(t.entry.key)
        ItemRules.HidePopover()
    end)

    p.removeBtn = makeFooterButton(p, ROW_W, "close", L.TIP_ACT_REMOVE_ROW, C.emberRim, C.emberBg, function()
        local t = p._target
        if not current(t) or not t.entry or inCombat() then
            ItemRules.HidePopover()
            return
        end
        ns.Tracker.RemoveItem(t.entry.key)
        ItemRules.HidePopover()
    end)

    function p:Refresh(openingTarget, forceQuote)
        self._target = openingTarget or resolveRuleTarget(self._rawTarget)
        local t = self._target
        if not t then return end
        if not current(t) or inCombat() then
            ItemRules.HidePopover()
            return
        end
        local rule = not t.ambiguous and ns.Prices.GetItemRule(t.id, t.key) or nil
        local activeMode = rule and rule.mode or "auto"

        ns.Media.SetTex(self.icon, t.icon or 134400)
        if (t.quality or 1) >= 2 then
            local rr, rg, rb = UI.QualityColor(t.quality)
            self.icon.keyline:SetColorTexture(rr, rg, rb, 0.70)
        else
            self.icon.keyline:SetColorTexture(0, 0, 0, 0.90)
        end
        ns.Media.SetText(self.title, t.name or L.RULE_ITEM)
        self.scope:SetText(t.ambiguous and L.RULE_UNIT or L.RULE_UNIT_SCOPE)
        local qr, qg, qb = UI.QualityTextColor(t.quality or 1)
        self.title:SetTextColor(qr, qg, qb, 1)

        local y = -61
        self.ambigNote:SetShown(t.ambiguous)
        if t.ambiguous then
            self.ambigNote:ClearAllPoints()
            self.ambigNote:SetPoint("TOPLEFT", 12, y)
            y = y - 34
        end

        -- Auto preview (ignoreRule = true)
        local entry = t.entry
        local autoQ = ns.Prices.GetQuote(t.link, t.id, forceQuote == true, nil, entry and entry.canDisenchant, true)
        local autoVal = autoQ and autoQ.value or t.sellPrice or 0
        local autoSrc = autoQ and autoQ.source or "VND"
        local autoTag = autoSrc == "VND" and L.SRC_CHIP_VND
            or (type(autoSrc) == "string" and autoSrc:find("%-DE$")) and L.SRC_CHIP_DE
            or L.SRC_CHIP_AH
        local autoTxt = ns.FormatGold(autoVal, true) .. " · " .. autoTag
        self.optAuto:ClearAllPoints()
        self.optAuto:SetPoint("TOPLEFT", 8, y)
        self.optAuto:SetState(activeMode == "auto", t.ambiguous, C.ok, autoTxt, UI.MoneyColor(autoVal, false))
        y = y - 30

        -- Market (AH) preview (hidden for soulbound items, which can never use AH pricing)
        local mktVal, _, mktStale, mktBound, mktFallback = ns.Prices.GetMarketPreview(t.link, t.id)
        local showMarket = not (t.isBound or mktBound)
        self.optMarket:SetShown(showMarket)
        if showMarket then
            local mktTxt, mktCol
            if mktVal then
                local prefix = mktFallback and "~" or ""
                mktTxt = prefix .. ns.FormatGold(mktVal, true) .. (mktStale and "!" or "")
                mktCol = (mktStale or mktFallback) and C.amber or UI.MoneyColor(mktVal, false)
            else
                mktTxt, mktCol = L.RULE_NO_AH, C.text3
            end
            self.optMarket:ClearAllPoints()
            self.optMarket:SetPoint("TOPLEFT", 8, y)
            self.optMarket:SetState(activeMode == "market", t.ambiguous, C.sky, mktTxt, mktCol)
            y = y - 30
        else
            self.optMarket:SetState(false, true, C.sky, "", C.textDim)
        end

        -- Vendor price
        local vndTxt = ns.FormatGold(t.sellPrice or 0, true)
        local vndAccent = (rule and rule.sell) and C.amber or C.gold
        self.optVendor:ClearAllPoints()
        self.optVendor:SetPoint("TOPLEFT", 8, y)
        self.optVendor:SetState(activeMode == "vendor", t.ambiguous, vndAccent, vndTxt, UI.MoneyColor(t.sellPrice or 0, false))
        y = y - 28

        local hasActiveSell = rule ~= nil and rule.mode == "vendor" and rule.sell == true
        local showSell = t.canSellRule or hasActiveSell
        self.sellRow:SetShown(showSell)
        if showSell then
            self.sellRow:ClearAllPoints()
            self.sellRow:SetPoint("TOPLEFT", 8, y)
            self.sellSwitch:Sync()
            local sc = hasActiveSell and C.amber or C.text2
            self.sellLbl:SetTextColor(sc[1], sc[2], sc[3], 1)
            y = y - 26
        end

        -- Custom price inline section
        self.customBox:ClearAllPoints()
        self.customBox:SetPoint("TOPLEFT", 8, y - 2)
        local isCustom = activeMode == "custom"
        local previous = self._savedPrice
        local saved = isCustom and (rule.copper or 0) or nil
        local input = saved and ns.Prices.FormatInputMoney(saved) or ""
        self._savedPrice = saved
        self.customDot:SetShown(isCustom)
        UI.Tint(self.customRing, isCustom and C.sky or (t.ambiguous and C.edge2 or C.textDim))
        self.customLbl:SetTextColor(isCustom and C.white[1] or C.text[1], isCustom and C.white[2] or C.text[2], isCustom and C.white[3] or C.text[3], 1)
        if isCustom then
            self.customActiveVal:SetText(L.RULE_SAVED:format(saved == 0 and "0g" or input))
            local cc = saved == 0 and C.text3 or C.sky
            self.customActiveVal:SetTextColor(cc[1], cc[2], cc[3], 1)
        end
        self.zeroBtn:SetSoftDisabled(t.ambiguous)
        eb:EnableMouse(not t.ambiguous)
        -- Clicking Apply releases focus before the click lands. Keep a draft across price and item updates.
        if openingTarget or (previous ~= saved and not eb:HasFocus()
            and eb:GetText() == (previous and ns.Prices.FormatInputMoney(previous) or "")) then
            eb:SetText(input)
        end
        self.syncCustomInput()
        y = y - 84

        -- Optional session footer (only when opened from a session loot row)
        self._count = entry and entry.count
        self._sold = entry and entry.soldCount
        if entry then
            local sold = (entry.soldCount or 0) >= (entry.count or 0) and (entry.count or 0) > 0
            local showSessBtn = not rule and not sold and (entry.forcedVendor or autoSrc ~= "VND")
            self.footDiv:ClearAllPoints()
            self.footDiv:SetPoint("TOPLEFT", 10, y - 2)
            self.footDiv:Show()
            y = y - 8
            self.sessionBtn:SetShown(showSessBtn)
            if showSessBtn then
                self.sessionBtn:ClearAllPoints()
                self.sessionBtn:SetPoint("TOPLEFT", 8, y)
                self.sessionBtn.lbl:SetText(entry.forcedVendor and L.TIP_ACT_VENDOR_AUTO or L.TIP_ACT_VENDOR_SESSION)
                y = y - 28
            end
            self.removeBtn:ClearAllPoints()
            self.removeBtn:SetPoint("TOPLEFT", 8, y)
            self.removeBtn:Show()
            y = y - 28
        else
            self.footDiv:Hide()
            self.sessionBtn:Hide()
            self.removeBtn:Hide()
        end

        self:SetHeight(math.abs(y) + 10)
    end

    p:SetScript("OnHide", function(self)
        syncEscapeSlot(false)
        self._rawTarget = nil
        self._target = nil
        self._fromHUD = nil
        if self.customInput and self.customInput.ClearFocus then self.customInput:ClearFocus() end
        if catcher then catcher:Hide() end
        hideTip()
    end)

    -- Most loot changes leave this one menu alone. Never requery price
    -- providers just because a copy dropped while typing a new price.
    ns.On("TRACKER_UPDATED", function()
        local t = p._target
        if not t or not t.entry then return end
        if not current(t) then ItemRules.HidePopover()
        elseif p._sold ~= t.entry.soldCount then p:Refresh()
        elseif p._count ~= t.entry.count then
            p._count = t.entry.count
            syncCustomInput()
        end
    end)

    return p
end

function ItemRules.ShowEntry(anchor, entry, fromHUD)
    if not entry then return false end
    return ItemRules.ShowPopover(anchor, {
        id = entry.id, key = entry.key, name = entry.name, quality = entry.quality,
        link = entry.link, icon = entry.icon, vendorPrice = entry.vendorPrice,
        ambiguousVariant = entry.ambiguousVariant, entry = entry, session = ns.db.session,
    }, fromHUD)
end

function ItemRules.ShowPopover(anchor, target, fromHUD)
    if inCombat() then return false end
    local resolved = resolveRuleTarget(target)
    if not current(resolved) then return false end
    local p = ensurePopover()
    if not p then return false end
    hideTip()
    p._rawTarget = target
    p._target = resolved
    p._fromHUD = fromHUD and true or false
    if p.customInput and p.customInput.ClearFocus then p.customInput:ClearFocus() end
    p:Refresh(resolved)
    p:ClearAllPoints()
    if anchor and anchor.GetCenter and UIParent and UIParent.GetWidth then
        local cx = anchor:GetCenter()
        local sw = UIParent:GetWidth()
        local aScale = (anchor.GetEffectiveScale and anchor:GetEffectiveScale()) or 1
        local uScale = (UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
        if ns.PlainNum(cx) and ns.PlainNum(sw) and sw > 0
            and ns.PlainNum(aScale) and aScale > 0 and ns.PlainNum(uScale) and uScale > 0 then
            if cx * (aScale / uScale) > sw * 0.55 then
                p:SetPoint("RIGHT", anchor, "LEFT", -6, 0)
            else
                p:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
            end
        else
            p:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
        end
    else
        p:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    syncEscapeSlot(true)
    if catcher then catcher:Show() end
    p:Show()
    return true
end

-- ---------------------------------------------------------------------------
-- Saved Item Rules Manager (sub-view inside Prices tab; zero extra top-level tab)
-- ---------------------------------------------------------------------------
-- Show the item without asking any price source until the player drops it.
local function cursorItem()
    local getCursor = _G.GetCursorInfo
    if inCombat() or type(getCursor) ~= "function" then return end
    local ok, kind, id, link = pcall(getCursor)
    if not ok or not ns.PlainStr(kind) or kind ~= "item" or not ns.PlainNum(id)
        or id <= 0 or id % 1 ~= 0 or ns.IsSecret(link) then return end
    if link ~= nil and link ~= "" then
        if not ns.PlainStr(link) or tonumber(link:match("|Hitem:(%d+)") or link:match("^item:(%d+)")) ~= id then return end
        return id, link
    end
    -- A bare ID cannot tell two equipment variants apart.
    local meta = ns.Prices.GetItemMeta(nil, id)
    if meta and meta.classID and meta.classID ~= 2 and meta.classID ~= 4 then return id end
end

local function ruleDropZone(parent, x, width, fullHeight)
    local UI, C, L = ns.UI, ns.UI.COLOR, ns.L
    local drop = CreateFrame("Button", nil, parent)
    drop:SetPoint("TOPLEFT", x, -56)
    drop:SetWidth(width)
    drop:RegisterForClicks("LeftButtonUp")
    drop.bg = drop:CreateTexture(nil, "BACKGROUND")
    drop.bg:SetAllPoints(drop)
    drop.border = UI.Border(drop, C.edge2, 0.90)
    drop.ico = UI.Unsnap(drop:CreateTexture(nil, "ARTWORK"))
    drop.ico:SetSize(14, 14)
    drop.ico:SetPoint("LEFT", 12, 0)
    ns.Media.SetIcon(drop.ico, "bag")
    UI.Tint(drop.ico, C.text2)
    drop.lbl = UI.Text(drop, 12, C.text2, "body")
    drop.lbl:SetWordWrap(false)

    local function paint(meta)
        local empty = drop.expanded
        local over = drop.itemID ~= nil
        local hasIcon = meta and meta.icon ~= nil or false
        if hasIcon and not drop.preview then drop.preview = UI.ItemIcon(drop, 44) end
        if drop.preview then
            local icon = drop.preview
            if hasIcon then
                ns.Media.SetTex(icon, meta.icon)
                icon:ClearAllPoints()
                if empty then
                    icon:SetSize(44, 44)
                    icon:SetPoint("BOTTOM", drop.lbl, "TOP", 0, 14)
                else
                    icon:SetSize(22, 22)
                    icon:SetPoint("CENTER", drop.ico, "CENTER")
                end
            end
            icon:SetShown(hasIcon)
            icon.keyline:SetShown(hasIcon)
        end
        if drop.note then
            drop.note:SetShown(empty)
            drop.note:SetText(meta and L.RULES_DROP_HINT or L.RULES_EMPTY)
        end
        drop.ico:SetShown(not empty and not hasIcon)
        local ink = over and C.gold or (empty and C.text or C.text2)
        drop.lbl:SetTextColor(ink[1], ink[2], ink[3], 1)
        ns.Media.SetText(drop.lbl, meta and meta.name or L.RULES_DROP_HINT)
        UI.SetColor(drop.bg, over and C.stone2 or (empty and C.stone or C.night))
        drop.border:SetColor(over and C.gold or C.edge2, over and 0.85 or (empty and 0.55 or 0.90))
        drop.border:SetShown(true)
    end
    function drop:Cancel()
        if not self.itemID then return end
        self.itemID, self.itemLink = nil, nil
        self:UnregisterEvent("CURSOR_CHANGED")
        paint()
    end
    function drop:Preview()
        if not self:IsVisible() then self:Cancel(); return end
        local id, link = cursorItem()
        if not id then self:Cancel(); return end
        if not self.itemID then self:RegisterEvent("CURSOR_CHANGED") end
        self.itemID, self.itemLink = id, link
        paint(ns.Prices.GetItemMeta(link, id))
    end
    function drop:SetExpanded(empty)
        if self.expanded == empty then return end
        self.expanded = empty
        self:SetHeight(empty and fullHeight or 34)
        self.lbl:ClearAllPoints()
        if empty then
            self.lbl:SetPoint("CENTER", 0, 8)
            self.lbl:SetWidth(width - 48)
            self.lbl:SetJustifyH("CENTER")
            ns.Media.SetFont(self.lbl, 15, "strong")
            if not self.note then
                self.note = UI.Text(self, 13, C.text3, "body")
                self.note:SetPoint("TOP", self.lbl, "BOTTOM", 0, -6)
            end
        else
            self.lbl:SetWidth(0)
            self.lbl:SetPoint("LEFT", self.ico, "RIGHT", 12, 0)
            self.lbl:SetPoint("RIGHT", -12, 0)
            self.lbl:SetJustifyH("LEFT")
            ns.Media.SetFont(self.lbl, 12, "body")
        end
        if self.itemID then self:Preview() else paint() end
    end
    local function accept(self)
        if not self:IsVisible() then return end
        local id, link = cursorItem()
        if id and self.itemID and (self.itemID ~= id or self.itemLink ~= link) then
            self:Preview()
            return
        end
        self:Cancel()
        if not id then return end
        if ItemRules.ShowPopover(self, { id = id, link = link }, false) then
            local clear = _G.ClearCursor
            local currentID, currentLink = cursorItem()
            if type(clear) == "function" and currentID == id and currentLink == link then pcall(clear) end
        end
    end
    drop:SetScript("OnReceiveDrag", accept)
    drop:SetScript("OnClick", accept)
    drop:SetScript("OnEvent", drop.Preview)
    drop:SetScript("OnEnter", drop.Preview)
    drop:SetScript("OnLeave", drop.Cancel)
    drop:SetScript("OnHide", drop.Cancel)
    return drop
end

function ItemRules.BuildManager(parent, width)
    local UI, C, L = ns.UI, ns.UI.COLOR, ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    p:Hide()
    manager = p

    local PAD = 16
    local W = width - PAD * 2
    local ROWS, HEADER = 9, 28
    local offset = 0
    local confirmClearUntil = 0
    local lastDeleted = nil
    local listCache, ruleIDs = {}, {}
    local loaded

    p.clearAllBtn = UI.ActionButton(p, 92, 26, "clear", L.STATS_RESET, "stone", function()
        local now = ns.Now()
        if #listCache == 0 and now >= confirmClearUntil then return end
        if now >= confirmClearUntil then
            confirmClearUntil = now + 4
            p:Refresh(true)
            C_Timer.After(4.1, function() if p:IsVisible() then p:Refresh(true) end end)
            return
        end
        confirmClearUntil = 0
        lastDeleted = nil
        ItemRules.HidePopover()
        if ns.Prices.ClearAllItemRules() == 0 then p:Refresh(true) end
    end)
    p.clearAllBtn:SetPoint("TOPRIGHT", -PAD, -15)

    p.undoBtn = UI.ActionButton(p, 114, 26, "reset", L.RULES_UNDO, "gold", function()
        local rec = lastDeleted
        lastDeleted = nil
        if not rec then return end
        local ok, err = ns.Tracker.SetItemRule(rec.key, rec.id, rec.mode, rec.copper, rec.sell, rec.link)
        if not ok and err == "loading" then ok = ns.Prices.RestoreItemRule(rec) end
        -- Successful edits already refresh the open page via PRICES_UPDATED.
        if not ok then p:Refresh(true) end
    end)
    p.undoBtn:Hide()

    local drop = ruleDropZone(p, PAD, W, 42 + HEADER + ROWS * 35 + 2)
    p.dropZone = drop

    local listBox = CreateFrame("Frame", nil, p)
    listBox:SetSize(W, HEADER + ROWS * 35 + 2)
    listBox:SetPoint("TOPLEFT", PAD, -98)
    UI.Panel(listBox)
    listBox:EnableMouse(true)
    if listBox.EnableMouseWheel then listBox:EnableMouseWheel(true) end
    local function moveRules(step)
        local maxOff = math.max(0, #listCache - ROWS)
        if maxOff == 0 then return end
        local nextOff = math.max(0, math.min(maxOff, offset + step))
        if nextOff ~= offset then
            ItemRules.HidePopover()
            offset = nextOff
            p:Refresh(true)
        end
    end
    listBox:SetScript("OnMouseWheel", function(_, delta)
        if ns.PlainNum(delta) then moveRules(delta > 0 and -1 or 1) end
    end)

    local headings = CreateFrame("Frame", nil, listBox)
    headings:SetPoint("TOPLEFT", 1, -1)
    headings:SetSize(W - 2, HEADER)
    local function heading(label, point, x)
        local fs = UI.Text(headings, 12, C.text3, "body")
        fs:SetPoint(point, x, 0)
        fs:SetText(label)
    end
    local BASIS_X = W - 346
    heading(L.RULE_ITEM, "LEFT", 9)
    heading(L.RULE_BASIS, "LEFT", BASIS_X)
    heading(L.RULE_UNIT, "RIGHT", -34)

    p.rows = {}
    local function createRuleRow(i)
        local r = CreateFrame("Button", nil, listBox)
        r:SetSize(W - 2, 34)
        r:SetPoint("TOPLEFT", 1, -1 - HEADER - (i - 1) * 35)
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        r.icon = UI.ItemIcon(r, 20)
        r.icon:SetPoint("LEFT", 8, 0)

        r.del = UI.IconButton(r, 20, "close", C.text3, C.emberRim, function()
            if not r._rule then return end
            local rec = r._rule
            lastDeleted = {
                id = rec.id,
                key = rec.key,
                ruleKey = rec.ruleKey,
                mode = rec.mode,
                copper = rec.copper,
                sell = rec.sell,
                link = rec.link,
                name = rec.name,
                quality = rec.quality,
                icon = rec.icon,
                untilAt = ns.Now() + 5,
            }
            ItemRules.HidePopover()
            ns.Prices.ClearItemRuleByKey(rec.ruleKey)
            C_Timer.After(5.1, function() if p:IsVisible() then p:Refresh(true) end end)
        end, true, r)
        r.del:SetPoint("RIGHT", -6, 0)

        r.val = UI.Text(r, 13, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", r.del, "LEFT", -8, 0)
        r.val:SetWidth(126)
        r.val:SetJustifyH("RIGHT")

        r.chipTxt = UI.Text(r, 12, C.text3, "strong")
        r.chipTxt:SetSize(176, 18)
        r.chipTxt:SetPoint("LEFT", BASIS_X, 0)
        r.chipTxt:SetJustifyH("LEFT")
        r.chipTxt:SetWordWrap(false)

        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r.chipTxt, "LEFT", -10, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        function r:ShowRuleTip()
            UI.SetColor(self.hl, C.stone2, 0.90)
            local tip, rec = _G.GameTooltip, self._rule
            if not tip or not rec then return end
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            if rec.link and tip.SetHyperlink then
                pcall(tip.SetHyperlink, tip, rec.link)
            else
                local qr, qg, qb = UI.QualityTextColor(rec.quality or 1)
                tip:AddLine(rec.name or L.RULE_ITEM, qr, qg, qb)
            end
            UI.TipSpacer(tip)
            local _, tipTitle, col = ItemRules.FormatChip(rec)
            UI.TipHeader(tip, L.TIP_VALUATION, C.gold, tipTitle, col)
            UI.TipHint(tip, L.TIP_KEY_LCLICK, L.RULES_EDIT_HINT)
            tip:Show()
        end
        r:SetScript("OnEnter", r.ShowRuleTip)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            hideTip()
        end)
        UI.RowClick(r, r, function(self)
            if not self._rule then return end
            ItemRules.ShowPopover(self, self._rule, false)
        end)
        p.rows[i] = r
    end

    -- One item with a rule of its own: shown only when Demonic Runes are relevant or already enabled.
    local special = UI.Box(p, PAD, -98 - HEADER - ROWS * 35 - 2 - 12, W)
    p.specialBox = special
    p.tDemonicRune = special:Add(UI.Toggle(special, special.inner, L.OPT_DEMONIC_RUNE, L.OPT_DEMONIC_RUNE_SUB,
        function() return ns.db.prices.demonicRuneAsDarkRune == true end,
        function(v)
            ns.db.prices.demonicRuneAsDarkRune = v
            ns.Prices.Refresh()
        end, 46))

    local function showDemonicRune()
        if ns.db.prices.demonicRuneAsDarkRune == true then return true end
        local runeID = ns.Prices.DEMONIC_RUNE_ID
        if ns.Prices.GetItemRule(runeID) then return true end
        local items = ns.db.session and ns.db.session.items
        if type(items) == "table" then
            for _, entry in pairs(items) do
                if entry and entry.id == runeID and (entry.count or 0) > 0 then return true end
            end
        end
        local getCount = C_Item and C_Item.GetItemCount or _G.GetItemCount
        if type(getCount) == "function" then
            local ok, cnt = pcall(getCount, runeID, false)
            if ok and ns.PlainNum(cnt) and cnt > 0 then return true end
        end
        return false
    end

    p:SetScript("OnHide", function()
        confirmClearUntil = 0
        lastDeleted = nil
        drop:Cancel()
        ItemRules.HidePopover()
    end)

    local function updateLoaded()
        if loaded and p:IsVisible() then
            ns.Prices.ListItemRules(listCache, loaded)
            p:Refresh(true)
        end
        loaded = nil
    end

    function p:ItemLoaded(id)
        if drop.itemID == id then drop:Preview() end
        if not ruleIDs[id] then return end
        if loaded then
            loaded[id] = true
            return
        end
        loaded = { [id] = true }
        -- Rebind a single page immediately, even during a click. A long
        -- list can receive dozens of results at once, so sort it once.
        if #listCache <= ROWS then updateLoaded() else C_Timer.After(0, updateLoaded) end
    end

    function p:Refresh(reuseList)
        local now = ns.Now()
        if confirmClearUntil > 0 and now >= confirmClearUntil then confirmClearUntil = 0 end
        if lastDeleted and now >= lastDeleted.untilAt then lastDeleted = nil end
        if not reuseList then
            loaded = nil
            listCache, ruleIDs = ns.Prices.ListItemRules()
        end
        local showRune = showDemonicRune()
        special:SetShown(showRune)
        if showRune then p.tDemonicRune:Sync() end
        local n = #listCache
        p.count = n

        local showClear = n > 0 or now < confirmClearUntil
        p.clearAllBtn:SetShown(showClear)
        if showClear then
            UI.SyncClearButton(p.clearAllBtn, now < confirmClearUntil, L.RULES_RESET_CONFIRM, false)
        end
        local showUndo = lastDeleted ~= nil
        p.undoBtn:SetShown(showUndo)
        if showUndo then
            p.undoBtn:ClearAllPoints()
            if showClear then
                p.undoBtn:SetPoint("RIGHT", p.clearAllBtn, "LEFT", -8, 0)
            else
                p.undoBtn:SetPoint("TOPRIGHT", -PAD, -15)
            end
        end

        listBox:SetShown(n > 0)
        drop:SetExpanded(n == 0)

        local maxOff = math.max(0, n - ROWS)
        if offset > maxOff then offset = maxOff end
        if offset < 0 then offset = 0 end
        if maxOff > 0 and not p.pager then
            p.pager = UI.PageSteps(p, moveRules, ROWS, PAD, -61)
            p.range = UI.Text(p, 12, C.text2, "num")
            p.range:SetPoint("RIGHT", p.pager.up, "LEFT", -5, 0)
        end
        if p.pager then
            drop:SetWidth(maxOff > 0 and W - 150 or W)
            p.pager:Sync(offset, maxOff)
            p.range:SetShown(maxOff > 0)
            if maxOff > 0 then p.range:SetText(L.LOOT_RANGE_FMT:format(offset + 1, offset + ROWS, n)) end
        end

        for i = #p.rows + 1, math.min(ROWS, n) do createRuleRow(i) end
        for i = 1, #p.rows do
            local r = p.rows[i]
            local rec = listCache[offset + i]
            if (r._rule and r._rule.ruleKey) ~= (rec and rec.ruleKey) then UI.RebindRow(r) end
            r._rule = rec
            if rec then
                local mktVal = (rec.mode ~= "custom" and rec.mode ~= "vendor")
                    and ns.Prices.GetMarketPreview(rec.link, rec.id) or nil
                local qual = rec.quality or 1
                local ico = rec.icon or 134400
                local nm = rec.name or L.RULE_ITEM
                local cVal = rec.copper or 0
                local sp = rec.sellPrice
                local sellFlag = rec.sell and true or false
                if not (r:IsShown() and r._cKey == rec.ruleKey and r._cMode == rec.mode and r._cSell == sellFlag
                    and r._cCopper == cVal and r._cSellPrice == sp and r._cMkt == mktVal
                    and r._cName == nm and r._cIcon == ico and r._cQual == qual) then
                    r._cKey, r._cMode, r._cSell = rec.ruleKey, rec.mode, sellFlag
                    r._cCopper, r._cSellPrice, r._cMkt = cVal, sp, mktVal
                    r._cName, r._cIcon, r._cQual = nm, ico, qual
                    r:Show()
                    ns.Media.SetTex(r.icon, ico)
                    if qual >= 2 then
                        local rr, rg, rb = UI.QualityColor(qual)
                        r.icon.keyline:SetColorTexture(rr, rg, rb, 0.65)
                    else
                        r.icon.keyline:SetColorTexture(0, 0, 0, 0.90)
                    end
                    r.name:SetText(nm)
                    local qr, qg, qb = UI.QualityTextColor(qual)
                    r.name:SetTextColor(qr, qg, qb, 1)

                    local chipTxt, label, chipCol = ItemRules.FormatChip(rec)
                    if rec.mode == "vendor" and rec.sell then label = L.RULE_MODE_SELL end
                    if rec.mode == "custom" and cVal == 0 then label = chipTxt end
                    r.chipTxt:SetText(label)
                    r.chipTxt:SetTextColor(chipCol[1], chipCol[2], chipCol[3], 1)

                    local valTxt, valCol
                    if rec.mode == "custom" then
                        valTxt = cVal == 0 and "0g" or ns.Prices.FormatInputMoney(cVal)
                        valCol = cVal == 0 and C.textDim or UI.MoneyColor(cVal, false)
                    elseif rec.mode == "vendor" then
                        valTxt = sp and ns.FormatGold(sp, true) or "–"
                        valCol = sp and UI.MoneyColor(sp, false) or C.text3
                    else
                        valTxt = mktVal and ns.FormatGold(mktVal, true) or "–"
                        valCol = mktVal and UI.MoneyColor(mktVal, false) or C.text3
                    end
                    r.val:SetText(valTxt)
                    r.val:SetTextColor(valCol[1], valCol[2], valCol[3], 1)
                end
            else
                r._cKey = nil
                r:Hide()
            end
            if _G.GameTooltip and _G.GameTooltip:IsOwned(r) then
                if rec then r:ShowRuleTip() else hideTip() end
            end
        end
    end
    return p
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        if manager then manager.dropZone:Cancel() end
        ItemRules.HidePopover()
    end)
    local function onItemData(_, id, success)
        if not ns.PlainNum(id) or ns.IsSecret(success) or success ~= true then return end
        if manager and manager:IsVisible() then manager:ItemLoaded(id) end
        local t = popover and popover._target
        if t and (t.id == id or (id == ns.Prices.DARK_RUNE_ID and ns.Prices.IsDemonicRuneProxy(t.id))) then
            -- The automatic preview has its own cache, even under a custom rule.
            popover:Refresh(nil, true)
        end
    end
    ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", onItemData)
    ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", onItemData)
end)

ns.On("HUD_CHANGED", function()
    if ns.db and ns.db.hud and (not ns.db.hud.shown or ns.db.hud.mode == "micro" or not ns.db.hud.showLootTicker) then
        ItemRules.HideHUDPopover()
    end
end)

ns.On("PRICES_UPDATED", function()
    if popover and popover:IsShown() then popover:Refresh() end
end)
