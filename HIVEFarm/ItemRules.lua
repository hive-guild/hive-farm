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

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

local function formatChip(rule, L, C)
    if not rule then return nil end
    if rule.mode == "market" then
        return L.SRC_CHIP_MARKET, L.RULE_MODE_MARKET, C.sky, C.skyBg, nil
    elseif rule.mode == "vendor" and rule.sell then
        return L.SRC_CHIP_RULE, L.LOOT_RULE_PRICE, C.amber, C.amberBg, nil
    elseif rule.mode == "vendor" then
        return L.SRC_CHIP_VND, L.RULE_MODE_VENDOR, C.gold, C.stone2, C.gold
    elseif rule.mode == "custom" then
        if (rule.copper or 0) <= 0 then
            return L.SRC_CHIP_IGNORED, L.RULE_MODE_IGNORE, C.textDim, C.stone2, nil
        end
        return L.SRC_CHIP_CUSTOM, L.RULE_MODE_CUSTOM, C.sky, C.skyBg, nil
    end
end
ItemRules.FormatChip = formatChip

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
    local name = target.name or (meta and meta.name) or ("Item #" .. tostring(id))
    local quality = target.quality or (meta and meta.quality) or 1
    local icon = target.icon or (meta and meta.icon) or 134400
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
    local liveLink = meta and ns.PlainStr(meta.link) and meta.link or nil
    if liveLink and type(key) == "string" and key ~= ("item:" .. id .. ":0")
        and ns.Tracker and ns.Tracker.ItemKey and ns.Tracker.ItemKey(liveLink, id) ~= key then
        liveLink = nil
    end
    return {
        id = id,
        key = key,
        link = link or liveLink,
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

    r.dot = r:CreateTexture(nil, "ARTWORK")
    r.dot:SetSize(6, 6)
    r.dot:SetPoint("LEFT", 10, 0)
    UI.SetColor(r.dot, C.edge2, 1)

    r.lbl = UI.Text(r, 13, C.text, "strong")
    r.lbl:SetPoint("LEFT", r.dot, "RIGHT", 8, 0)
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
        if r._disabled then
            UI.SetColor(r.bg, C.stone2, 0)
            UI.SetColor(r.dot, C.edge, 0.55)
            r.lbl:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
            r.val:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
        elseif r._active then
            UI.SetColor(r.bg, C.stone2, r._hovered and 0.98 or 0.80)
            UI.SetColor(r.dot, r._accent, 1)
            r.lbl:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        else
            UI.SetColor(r.bg, C.stone2, r._hovered and 0.65 or 0)
            UI.SetColor(r.dot, r._hovered and C.text2 or C.edge2, 1)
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

local function ensurePopover()
    if popover then return popover end
    if type(CreateFrame) ~= "function" then return nil end
    local UI, C, L = ns.UI, ns.UI.COLOR, ns.L
    local W = 296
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
    UI.Slab(p, C.night, 0.99, C.edge2)
    UI.OuterKeyline(p, 0.92)
    UI.AddSheen(p, 24)

    p.icon = UI.ItemIcon(p, 20)
    p.icon:SetPoint("TOPLEFT", 12, -11)

    p.closeBtn = UI.IconButton(p, 22, "close", C.text2, C.emberRim, function()
        ItemRules.HidePopover()
    end, true)
    p.closeBtn:SetPoint("TOPRIGHT", -8, -10)

    p.title = UI.Text(p, 13, C.text, "strong")
    p.title:SetPoint("LEFT", p.icon, "RIGHT", 8, 0)
    p.title:SetPoint("RIGHT", p.closeBtn, "LEFT", -6, 0)
    p.title:SetJustifyH("LEFT")
    p.title:SetWordWrap(false)

    local headDiv = p:CreateTexture(nil, "ARTWORK")
    headDiv:SetPoint("TOPLEFT", 10, -40)
    headDiv:SetPoint("TOPRIGHT", -10, -40)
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
        if t.session and t.session ~= ns.db.session then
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
    p.customBox:SetSize(ROW_W, 74)
    p.customBox:SetPoint("TOPLEFT", 8, -162)

    p.customDot = p.customBox:CreateTexture(nil, "ARTWORK")
    p.customDot:SetSize(6, 6)
    p.customDot:SetPoint("TOPLEFT", 10, -10)
    UI.SetColor(p.customDot, C.edge2, 1)

    p.customLbl = UI.Text(p.customBox, 13, C.text, "strong")
    p.customLbl:SetPoint("LEFT", p.customDot, "RIGHT", 8, 0)
    p.customLbl:SetText(L.RULE_MODE_CUSTOM)

    p.customActiveVal = UI.Text(p.customBox, 12, C.sky, "num")
    p.customActiveVal:SetPoint("TOPRIGHT", -10, -7)

    local eb = CreateFrame("EditBox", "HIVEFarmCustomPriceInput", p.customBox)
    eb:SetSize(126, 24)
    eb:SetPoint("TOPLEFT", 22, -26)
    if eb.SetAutoFocus then eb:SetAutoFocus(false) end
    if eb.SetMaxLetters then eb:SetMaxLetters(20) end
    if eb.SetTextInsets then eb:SetTextInsets(7, 7, 0, 0) end
    eb:SetJustifyH("LEFT")
    ns.Media.SetFont(eb, 13, "num")
    eb:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    local ebBg = eb:CreateTexture(nil, "BACKGROUND")
    ebBg:SetAllPoints(eb)
    UI.SetColor(ebBg, C.void, 0.96)
    local ebBorder = UI.Border(eb, C.edge2, 0.95)
    p.customInput = eb
    p.customBorder = ebBorder

    p.customPlaceholder = UI.Hint(eb, 12, C.textDim)
    p.customPlaceholder:SetPoint("LEFT", 7, 0)
    p.customPlaceholder:SetText(L.RULE_CUSTOM_PLACEHOLDER)

    p.customPreview = UI.Text(p.customBox, 12, C.text3, "body")
    p.customPreview:SetPoint("TOPLEFT", 22, -54)
    p.customPreview:SetWidth(ROW_W - 30)
    p.customPreview:SetJustifyH("LEFT")
    p.customPreview:SetWordWrap(false)

    local function syncCustomInput()
        local txt = eb.GetText and eb:GetText() or ""
        local empty = txt == ""
        local focused = eb.HasFocus and eb:HasFocus()
        p.customPlaceholder:SetShown(empty and not focused)
        if empty then
            ebBorder:SetColor(focused and C.gold or C.edge2, 0.95)
            p.customPreview:SetText(L.RULE_CUSTOM_HINT)
            p.customPreview:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            p.applyBtn:SetSoftDisabled(true)
            return nil
        end
        local copper = ns.Prices.ParseMoney(txt)
        if copper ~= nil then
            ebBorder:SetColor(focused and C.gold or C.edge2, 0.95)
            if copper == 0 then
                p.customPreview:SetText("= " .. L.RULE_MODE_IGNORE)
                p.customPreview:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            else
                p.customPreview:SetText("= " .. ns.FormatCoins(copper))
                local mc = UI.MoneyColor(copper, true)
                p.customPreview:SetTextColor(mc[1], mc[2], mc[3], 1)
            end
            p.applyBtn:SetSoftDisabled(p._target and p._target.ambiguous)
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
        if copper == nil or (p._target and p._target.ambiguous) then return end
        applyRule("custom", copper, false)
    end

    p.zeroBtn = UI.Button(p.customBox, 44, 24, "0g", "stone", function()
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

    p.applyBtn = UI.Button(p.customBox, 72, 24, L.RULE_APPLY, "emerald", commitCustom)
    p.applyBtn:SetPoint("LEFT", p.zeroBtn, "RIGHT", 6, 0)

    eb:SetScript("OnEditFocusGained", function() syncCustomInput() end)
    eb:SetScript("OnEditFocusLost", function() syncCustomInput() end)
    eb:SetScript("OnTextChanged", function() syncCustomInput() end)
    eb:SetScript("OnEnterPressed", function(self)
        commitCustom()
        if self.ClearFocus then self:ClearFocus() end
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
        if not t or not t.entry or (t.session and t.session ~= ns.db.session) then
            ItemRules.HidePopover()
            return
        end
        ns.Tracker.ToggleForceVendorItem(t.entry.key)
        ItemRules.HidePopover()
    end)

    p.removeBtn = makeFooterButton(p, ROW_W, "close", L.TIP_ACT_REMOVE_ROW, C.emberRim, C.emberBg, function()
        local t = p._target
        if not t or not t.entry or (t.session and t.session ~= ns.db.session) then
            ItemRules.HidePopover()
            return
        end
        ns.Tracker.RemoveItem(t.entry.key)
        ItemRules.HidePopover()
    end)

    function p:Refresh()
        if self._rawTarget then
            self._target = resolveRuleTarget(self._rawTarget)
        end
        local t = self._target
        if not t then return end
        if t.session and t.session ~= ns.db.session then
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
        self.title:SetText(t.name or "Item")
        local qr, qg, qb = UI.QualityTextColor(t.quality or 1)
        self.title:SetTextColor(qr, qg, qb, 1)

        local y = -46
        self.ambigNote:SetShown(t.ambiguous)
        if t.ambiguous then
            self.ambigNote:ClearAllPoints()
            self.ambigNote:SetPoint("TOPLEFT", 12, y)
            y = y - 34
        end

        -- Auto preview (ignoreRule = true)
        local autoQ = ns.Prices.GetQuote(t.link, t.id, false, nil, nil, true)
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

        -- Market (AH) preview
        local mktVal, _, mktStale, mktBound, mktFallback = ns.Prices.GetMarketPreview(t.link, t.id)
        local mktDis = t.ambiguous or t.isBound or mktBound
        local mktTxt, mktCol
        if mktBound or t.isBound then
            mktTxt, mktCol = L.RULE_SOULBOUND, C.textDim
        elseif mktVal then
            local prefix = mktFallback and "~" or ""
            mktTxt = prefix .. ns.FormatGold(mktVal, true) .. (mktStale and "!" or "")
            mktCol = (mktStale or mktFallback) and C.amber or UI.MoneyColor(mktVal, false)
        else
            mktTxt, mktCol = L.RULE_NO_AH, C.text3
        end
        self.optMarket:ClearAllPoints()
        self.optMarket:SetPoint("TOPLEFT", 8, y)
        self.optMarket:SetState(activeMode == "market", mktDis, C.sky, mktTxt, mktCol)
        y = y - 30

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
        UI.SetColor(self.customDot, isCustom and C.sky or C.edge2, 1)
        self.customLbl:SetTextColor(isCustom and C.white[1] or C.text[1], isCustom and C.white[2] or C.text[2], isCustom and C.white[3] or C.text[3], 1)
        if isCustom then
            local cVal = rule.copper or 0
            self.customActiveVal:SetText(cVal == 0 and L.SRC_CHIP_IGNORED or ns.FormatGold(cVal, true))
            local cc = cVal == 0 and C.text3 or C.sky
            self.customActiveVal:SetTextColor(cc[1], cc[2], cc[3], 1)
            self.customActiveVal:Show()
        else
            self.customActiveVal:Hide()
        end
        self.zeroBtn:SetSoftDisabled(t.ambiguous)
        self.customInput:EnableMouse(not t.ambiguous)
        if not (self.customInput.HasFocus and self.customInput:HasFocus()) then
            self.customInput:SetText(isCustom and ns.Prices.FormatInputMoney(rule.copper or 0) or "")
        end
        self.syncCustomInput()
        y = y - 78

        -- Optional session footer (only when opened from a session loot row)
        local entry = t.entry
        if entry then
            local sold = (entry.soldCount or 0) >= (entry.count or 0) and (entry.count or 0) > 0
            local showSessBtn = not rule and not sold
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

    return p
end

function ItemRules.ShowPopover(anchor, target, fromHUD)
    if inCombat() then return false end
    local resolved = resolveRuleTarget(target)
    if not resolved then return false end
    local p = ensurePopover()
    if not p then return false end
    hideTip()
    p._rawTarget = target
    p._target = resolved
    p._fromHUD = fromHUD and true or false
    if p.customInput and p.customInput.ClearFocus then p.customInput:ClearFocus() end
    p.customInput:SetText("")
    p:Refresh()
    p:ClearAllPoints()
    if anchor and anchor.GetCenter and UIParent and UIParent.GetWidth then
        local cx = anchor:GetCenter()
        local sw = UIParent:GetWidth()
        local aScale = (anchor.GetEffectiveScale and anchor:GetEffectiveScale()) or 1
        local uScale = (UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
        if ns.PlainNum(cx) and ns.PlainNum(sw) and sw > 0
            and ns.PlainNum(aScale) and aScale > 0 and ns.PlainNum(uScale) and uScale > 0 then
            if cx * (aScale / uScale) > sw * 0.55 then
                p:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -6, 12)
            else
                p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 12)
            end
        else
            p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 12)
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
function ItemRules.BuildManager(parent, width, onBack)
    local UI, C, L = ns.UI, ns.UI.COLOR, ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    p:Hide()
    manager = p

    local PAD = 16
    local W = width - PAD * 2
    local ROWS = 9
    local offset = 0
    local confirmClearUntil = 0
    local listCache = {}

    p.head = UI.Text(p, 28, C.text, "title")
    p.head:SetPoint("TOPLEFT", PAD, -13)
    p.head:SetText((ns.Upper(L.RULES_TITLE)))

    p.countFs = UI.Text(p, 12, C.text3, "body")
    p.countFs:SetPoint("LEFT", p.head, "RIGHT", 12, -2)

    p.backBtn = UI.Button(p, 78, 26, L.RULES_BACK, "stone", function()
        ItemRules.HidePopover()
        if onBack then onBack() end
    end)
    p.backBtn:SetPoint("TOPRIGHT", -PAD, -15)

    p.clearAllBtn = UI.ActionButton(p, 92, 26, "clear", L.STATS_RESET, "stone", function()
        local now = ns.Now()
        if #listCache == 0 and now >= confirmClearUntil then return end
        if now >= confirmClearUntil then
            confirmClearUntil = now + 4
            p:Refresh()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
            return
        end
        confirmClearUntil = 0
        ItemRules.HidePopover()
        ns.Prices.ClearAllItemRules()
        p:Refresh()
    end)
    p.clearAllBtn:SetPoint("RIGHT", p.backBtn, "LEFT", -8, 0)

    -- Drop zone: drag any item from bags to immediately set a price rule
    local drop = CreateFrame("Button", nil, p)
    drop:SetSize(W, 34)
    drop:SetPoint("TOPLEFT", PAD, -56)
    drop:EnableMouse(true)
    if drop.RegisterForClicks then drop:RegisterForClicks("LeftButtonUp") end
    drop.bg = drop:CreateTexture(nil, "BACKGROUND")
    drop.bg:SetAllPoints(drop)
    UI.SetColor(drop.bg, C.night, 1)
    drop.border = UI.Border(drop, C.edge2, 0.90)

    drop.ico = UI.Unsnap(drop:CreateTexture(nil, "ARTWORK"))
    drop.ico:SetSize(14, 14)
    drop.ico:SetPoint("LEFT", 12, 0)
    ns.Media.SetIcon(drop.ico, "bag")
    drop.ico:SetVertexColor(C.text2[1], C.text2[2], C.text2[3], 1)

    drop.lbl = UI.Text(drop, 12, C.text2, "body")
    drop.lbl:SetPoint("LEFT", drop.ico, "RIGHT", 8, 0)
    drop.lbl:SetPoint("RIGHT", -12, 0)
    drop.lbl:SetJustifyH("LEFT")
    drop.lbl:SetWordWrap(false)
    drop.lbl:SetText(L.RULES_DROP_HINT)

    local function acceptCursorItem(self)
        local getCursor = _G.GetCursorInfo
        if type(getCursor) ~= "function" then return end
        local ok, kind, itemID, itemLink = pcall(getCursor)
        if not ok or kind ~= "item" or not ns.PlainNum(itemID) then return end
        local clearCur = _G.ClearCursor
        if type(clearCur) == "function" then pcall(clearCur) end
        local link = ns.PlainStr(itemLink) and itemLink or nil
        local key = ns.Tracker and ns.Tracker.ItemKey(link, itemID) or ("item:" .. itemID .. ":0")
        ItemRules.ShowPopover(self, { id = itemID, key = key, link = link }, false)
    end
    drop:SetScript("OnReceiveDrag", acceptCursorItem)
    drop:SetScript("OnClick", acceptCursorItem)
    drop:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 0.92)
        self.border:SetColor(C.gold, 0.85)
    end)
    drop:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.night, 1)
        self.border:SetColor(C.edge2, 0.90)
    end)
    p.dropZone = drop

    local listBox = CreateFrame("Frame", nil, p)
    listBox:SetSize(W, ROWS * 35 + 2)
    listBox:SetPoint("TOPLEFT", PAD, -98)
    UI.Panel(listBox)
    listBox:EnableMouse(true)
    if listBox.EnableMouseWheel then listBox:EnableMouseWheel(true) end
    listBox:SetScript("OnMouseWheel", function(_, delta)
        local maxOff = math.max(0, #listCache - ROWS)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, offset + step))
        if nextOff ~= offset then
            offset = nextOff
            p:Refresh()
        end
    end)

    p.empty = UI.Hint(listBox, 13, C.text2)
    p.empty:SetPoint("CENTER", 0, 0)
    p.empty:SetWidth(W - 80)
    p.empty:SetJustifyH("CENTER")
    p.empty:SetWordWrap(true)
    p.empty:SetText(L.RULES_EMPTY)

    p.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, listBox)
        r:SetSize(W - 2, 34)
        r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 35)
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        r.icon = UI.ItemIcon(r, 20)
        r.icon:SetPoint("LEFT", 8, 0)

        r.del = UI.IconButton(r, 20, "close", C.edge2, C.emberRim, function()
            if not r._rule then return end
            ItemRules.HidePopover()
            ns.Prices.ClearItemRuleByKey(r._rule.ruleKey)
        end, true)
        r.del:SetPoint("RIGHT", -6, 0)

        r.val = UI.Text(r, 13, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", r.del, "LEFT", -8, 0)
        r.val:SetWidth(90)
        r.val:SetJustifyH("RIGHT")

        r.chipBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        r.chipBg:SetSize(74, 18)
        r.chipBg:SetPoint("RIGHT", r.val, "LEFT", -10, 0)
        r.chipBorder = UI.RectBorder(r, r.chipBg, C.edge, 0)
        r.chipTxt = UI.Text(r, 12, C.text2, "caps")
        r.chipTxt:SetPoint("CENTER", r.chipBg, "CENTER", 0, 0)

        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r.chipBg, "LEFT", -10, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r:SetScript("OnEnter", function(self)
            UI.SetColor(self.hl, C.stone2, 0.90)
            local tip, rec = _G.GameTooltip, self._rule
            if not tip or not rec then return end
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            if rec.link and tip.SetHyperlink then
                pcall(tip.SetHyperlink, tip, rec.link)
            else
                local qr, qg, qb = UI.QualityTextColor(rec.quality or 1)
                tip:AddLine(rec.name or "Item", qr, qg, qb)
            end
            UI.TipSpacer(tip)
            local _, tipTitle, col = formatChip(rec, L, C)
            UI.TipHeader(tip, L.TIP_VALUATION, C.gold, tipTitle, col)
            UI.TipHint(tip, L.TIP_KEY_LCLICK, L.RULES_EDIT_HINT)
            tip:Show()
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            hideTip()
        end)
        r:SetScript("OnClick", function(self)
            if not self._rule then return end
            ItemRules.ShowPopover(self, self._rule, false)
        end)
        p.rows[i] = r
    end

    -- One item with a rule of its own: Demonic Runes sell at the Dark Rune's price
    local special = UI.Box(p, PAD, -98 - ROWS * 35 - 2 - 12, W)
    p.tDemonicRune = special:Add(UI.Toggle(special, special.inner, L.OPT_DEMONIC_RUNE, L.OPT_DEMONIC_RUNE_SUB,
        function() return ns.db.prices.demonicRuneAsDarkRune == true end,
        function(v)
            ns.db.prices.demonicRuneAsDarkRune = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end, 46))

    p:SetScript("OnHide", function()
        confirmClearUntil = 0
        ItemRules.HidePopover()
    end)

    function p:Refresh()
        local now = ns.Now()
        if confirmClearUntil > 0 and now >= confirmClearUntil then confirmClearUntil = 0 end
        listCache = ns.Prices.ListItemRules()
        p.tDemonicRune:Sync()
        local n = #listCache
        p.countFs:SetText(n == 0 and "" or (n == 1 and L.RULES_COUNT_ONE or L.RULES_COUNT_FMT:format(n)))

        if now < confirmClearUntil then
            p.clearAllBtn:SetSoftDisabled(false)
            p.clearAllBtn:SetAction("clear", L.STATS_RESET_CONFIRM)
            p.clearAllBtn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            p.clearAllBtn:SetAction("clear", L.STATS_RESET)
            p.clearAllBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.text3, C.text2, C.text3, 0.70)
            p.clearAllBtn:SetSoftDisabled(n == 0)
        end

        p.empty:SetShown(n == 0)

        local maxOff = math.max(0, n - ROWS)
        if offset > maxOff then offset = maxOff end
        if offset < 0 then offset = 0 end

        for i = 1, ROWS do
            local r = p.rows[i]
            local rec = listCache[offset + i]
            r._rule = rec
            if rec then
                local mktVal = (rec.mode ~= "custom" and rec.mode ~= "vendor")
                    and ns.Prices.GetMarketPreview(rec.link, rec.id) or nil
                local qual = rec.quality or 1
                local ico = rec.icon or 134400
                local nm = rec.name or "Item"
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

                    local chipTxt, _, chipCol, chipBg, chipBorder = formatChip(rec, L, C)
                    r.chipTxt:SetText(chipTxt or "")
                    r.chipTxt:SetTextColor(chipCol[1], chipCol[2], chipCol[3], 1)
                    UI.SetColor(r.chipBg, chipBg, 0.95)
                    r.chipBorder:SetColor(chipBorder or C.edge, chipBorder and 0.65 or 0)

                    local valTxt, valCol
                    if rec.mode == "custom" then
                        valTxt = cVal == 0 and "0g" or ns.FormatGold(cVal, true)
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
        end
    end
    return p
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        ItemRules.HidePopover()
    end)
    local function onItemData()
        if manager and manager:IsShown() then manager:Refresh() end
        if popover and popover:IsShown() then popover:Refresh() end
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
    if manager and manager:IsShown() then manager:Refresh() end
    if popover and popover:IsShown() then popover:Refresh() end
end)
