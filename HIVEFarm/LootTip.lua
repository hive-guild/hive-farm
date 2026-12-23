-- LootTip.lua: the HUD loot list's own tooltip with a large item icon, what all of them are worth and how that adds up.
-- Holding Shift swaps it for WoW's item tooltip. One frame, built on the first hover, no events while hidden.
local _, ns = ...

local LootTip = {}
ns.LootTip = LootTip

local UI = ns.UI
local C = UI.COLOR
local PAD, ICON, ROW_H = 12, 40, 18
local MIN_W, MAX_W = 248, 340
local MAX_ROWS = 6

local panel, owner, entry
local sourceNames

-- Price source code -> the name players know it by.
function LootTip.SourceNames()
    if not sourceNames then
        local L = ns.L
        sourceNames = {
            TSM = L.SRC_TSM, ATR = L.SRC_AUCTIONATOR, NF = L.SRC_NAOWH,
            GW = L.SRC_GOLDWRIGHT, AHDB = L.SRC_AHDB, AUC = L.SRC_AUCTIONEER, AUX = L.SRC_AUX, VND = L.SRC_CHIP_VND,
        }
    end
    return sourceNames
end

local function width(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    return ns.PlainNum(w) and math.ceil(w) or 0
end

local function shiftDown()
    return type(IsShiftKeyDown) == "function" and IsShiftKeyDown() and true or false
end

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- Where the price comes from, in the same words and colours as the session window.
local function priceSource(it)
    local L, src = ns.L, it.source or "VND"
    if it.pendingQualityCheck then return L.PRICE_PENDING, C.amber end
    if (it.soldCount or 0) >= it.count then return L.SRC_CHIP_SOLD, C.okText end
    local rule = ns.Prices.GetEntryRule(it)
    local mode = rule and rule.mode
    if mode == "custom" then
        if (rule.copper or 0) == 0 then return L.RULE_MODE_IGNORE, C.textDim end
        return L.RULE_MODE_CUSTOM, C.sky
    elseif mode == "vendor" then
        if rule.sell then return L.LOOT_RULE_PRICE, C.amber end
        return L.RULE_MODE_VENDOR, C.gold
    elseif it.forcedVendor then
        return L.RULE_MODE_VENDOR, C.gold
    end
    local names = LootTip.SourceNames()
    local base = src:match("^(.-)%-DE$")
    if base then
        return names[base] and (L.DE_BTN_NAME .. " · " .. names[base]) or L.DE_BTN_NAME, C.arcane
    elseif src == "VND" then
        return L.SRC_CHIP_VND, C.text
    end
    local name = names[src] or L.SRC_CHIP_AH
    if it.stale then return L.TIP_LOOT_STALE:format(name), C.amber end
    return name, C.text
end

local function lastDrop(at)
    local L = ns.L
    if not ns.PlainNum(at) then return nil end
    local minutes = math.floor(math.max(0, ns.Now() - at) / 60)
    if minutes < 1 then return L.TIP_LOOT_NOW end
    if minutes < 60 then return L.TIP_LOOT_MINUTES:format(minutes) end
    return L.TIP_LOOT_HOURS:format(math.floor(minutes / 60))
end

local function build()
    local f = CreateFrame("Frame", "HIVEFarmLootTip", UIParent)
    f:SetFrameStrata("TOOLTIP")
    f:SetClampedToScreen(true)
    f:EnableMouse(false)
    f:SetSize(MIN_W, 100)
    UI.OuterKeyline(f, 0.85)
    UI.Slab(f, C.void, 0.97, C.edge2)
    UI.AddSheen(f, 38)

    f.icon = UI.ItemIcon(f, ICON)
    f.icon:SetPoint("TOPLEFT", PAD, -PAD)
    f.icon.keyline:ClearAllPoints()
    f.icon.keyline:SetPoint("TOPLEFT", f.icon, "TOPLEFT", -2, 2)
    f.icon.keyline:SetPoint("BOTTOMRIGHT", f.icon, "BOTTOMRIGHT", 2, -2)

    f.name = UI.Text(f, 15, C.text, "strong")
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 11, -2)
    f.sub = UI.Text(f, 12, C.text3, "body")
    f.sub:SetJustifyH("LEFT")
    f.sub:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMRIGHT", 11, 3)

    local function rule(alpha)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetHeight(1)
        UI.SetColor(t, C.edge, alpha)
        return t
    end
    f.line = rule(0.9)
    f.line:SetPoint("TOPLEFT", PAD, -(PAD + ICON + 11))
    f.line:SetPoint("TOPRIGHT", -PAD, -(PAD + ICON + 11))

    f.valueLbl = UI.Text(f, 13, C.text2, "body")
    f.valueLbl:SetPoint("LEFT", f, "TOPLEFT", PAD, -(PAD + ICON + 29))
    f.value = UI.Text(f, 20, C.gold, "num")
    f.value:SetPoint("RIGHT", f, "TOPRIGHT", -PAD, -(PAD + ICON + 29))

    f.rows = {}
    for i = 1, MAX_ROWS do
        local r = { l = UI.Text(f, 12, C.text3, "body"), r = UI.Text(f, 12, C.text, "strong") }
        f.rows[i] = r
    end
    f.note = UI.Text(f, 12, C.text2, "body")
    f.note:SetJustifyH("LEFT")

    f.foot = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.foot:SetPoint("BOTTOMLEFT", 1, 1)
    f.foot:SetPoint("BOTTOMRIGHT", -1, 1)
    UI.SetColor(f.foot, C.stone, 1)
    f.footLine = rule(0.9)
    f.footLine:SetPoint("TOPLEFT", f.foot, "TOPLEFT", 0, 0)
    f.footLine:SetPoint("TOPRIGHT", f.foot, "TOPRIGHT", 0, 0)
    f.hints = {}
    for i = 1, 2 do
        f.hints[i] = { l = UI.Text(f, 12, C.text2, "strong"), r = UI.Text(f, 12, C.text3, "body") }
    end

    f:SetScript("OnEvent", function() LootTip.Refresh() end)
    f:Hide()
    return f
end

local function fill(it)
    local L, f = ns.L, panel
    local count, sold = it.count or 0, it.soldCount or 0
    local total, unsold = it.totalValue or 0, count - sold
    local pending = it.pendingQualityCheck and true or false
    local quality = it.quality or 1

    ns.Media.SetTex(f.icon, it.icon or 134400)
    local qr, qg, qb = UI.QualityColor(quality)
    if quality == 1 then qr, qg, qb = C.edge2[1], C.edge2[2], C.edge2[3] end
    f.icon.keyline:SetColorTexture(qr, qg, qb, 0.9)
    f.name:SetText(it.name or "?")
    f.name:SetTextColor(UI.QualityTextColor(quality))
    local last = lastDrop(it.lastAt)
    f.sub:SetText(L.TIP_LOOT_COUNT:format(count) .. (last and (" · " .. last) or ""))

    f.valueLbl:SetText(count > 1 and L.TIP_LOOT_TOTAL or L.TIP_LOOT_VALUE)
    f.value:SetText(pending and "–" or ns.FormatCoins(total))
    local vc = pending and C.text3 or UI.MoneyColor(total, true)
    f.value:SetTextColor(vc[1], vc[2], vc[3], 1)

    local n, widest = 0, width(f.valueLbl) + 20 + width(f.value)
    local function row(left, right, col, leftCol)
        if n >= MAX_ROWS then return end
        n = n + 1
        local r = f.rows[n]
        local lc = leftCol or C.text3
        r.l:SetText(left)
        r.l:SetTextColor(lc[1], lc[2], lc[3], 1)
        r.r:SetText(right)
        r.r:SetTextColor(col[1], col[2], col[3], 1)
        widest = math.max(widest, width(r.l) + 20 + width(r.r))
    end
    if count > 1 and unsold > 0 and not pending then
        row(L.TIP_LOOT_EACH, unsold .. " × " .. ns.FormatCoins(it.unitValue or 0), C.text)
    end
    local src, srcCol = priceSource(it)
    row(L.TIP_LOOT_PRICE, src, srcCol)
    if sold > 0 then
        row(L.MERCHANT_SOLD:format(sold), ns.FormatCoins(it.soldCopper or 0), C.okText)
    end
    local cand = ns.Disenchant and ns.Disenchant.GetCandidate and ns.Disenchant.GetCandidate(it.key)
    if cand then row(L.DE_BTN_NAME, "+" .. ns.FormatCoins(cand.gain), C.arcane, C.arcane) end
    local character = ns.Tracker.LootCharacter(it)
    if character then row(L.LOOTED_BY, character, C.text) end

    local proxy = it.id == ns.Prices.DEMONIC_RUNE_ID and it.source and it.source ~= "VND" and it.source ~= "CUSTOM"
        and not it.forcedVendor and not ns.Prices.GetEntryRule(it)

    local hints = 0
    local function hint(key, act)
        hints = hints + 1
        f.hints[hints].l:SetText(key)
        f.hints[hints].r:SetText(act)
        widest = math.max(widest, width(f.hints[hints].l) + 20 + width(f.hints[hints].r))
    end
    if not inCombat() then hint(L.TIP_KEY_RCLICK, L.TIP_ACT_PRICE_MENU) end
    if ns.PlainStr(it.link) then hint(L.TIP_LOOT_SHIFT, L.TIP_LOOT_WOW) end

    widest = math.max(widest, ICON + 11 + math.max(width(f.name), width(f.sub)))
    local w = math.max(MIN_W, math.min(MAX_W, widest + 2 * PAD))
    f:SetWidth(w)
    f.name:SetWidth(w - 2 * PAD - ICON - 11)

    local y = PAD + ICON + 11 + 36
    for i = 1, MAX_ROWS do
        local r, on = f.rows[i], i <= n
        r.l:SetShown(on)
        r.r:SetShown(on)
        if on then
            r.l:ClearAllPoints()
            r.r:ClearAllPoints()
            r.l:SetPoint("LEFT", f, "TOPLEFT", PAD, -(y + ROW_H / 2))
            r.r:SetPoint("RIGHT", f, "TOPRIGHT", -PAD, -(y + ROW_H / 2))
            y = y + ROW_H
        end
    end
    f.note:SetShown(proxy and true or false)
    if proxy then
        f.note:SetWidth(w - 2 * PAD)
        f.note:SetText(L.TIP_DEMONIC_RUNE_PROXY)
        f.note:ClearAllPoints()
        f.note:SetPoint("TOPLEFT", PAD, -(y + 3))
        local h = f.note.GetStringHeight and f.note:GetStringHeight()
        y = y + 6 + math.max(14, ns.PlainNum(h) and math.ceil(h) or 0)
    end
    y = y + 8
    local footH = hints > 0 and (hints * ROW_H + 10) or 0
    f.foot:SetShown(hints > 0)
    f.footLine:SetShown(hints > 0)
    if hints > 0 then f.foot:SetHeight(footH) end
    for i = 1, #f.hints do
        local r, on = f.hints[i], i <= hints
        r.l:SetShown(on)
        r.r:SetShown(on)
        if on then
            local mid = y + 5 + (i - 0.5) * ROW_H
            r.l:ClearAllPoints()
            r.r:ClearAllPoints()
            r.l:SetPoint("LEFT", f, "TOPLEFT", PAD, -mid)
            r.r:SetPoint("RIGHT", f, "TOPRIGHT", -PAD, -mid)
        end
    end
    f:SetHeight(y + footH + 1)
end

-- Beside the HUD, on the side with more room. The HUD has its own scale.
local function place()
    local f, right = panel, false
    local cx, sw = owner:GetCenter(), UIParent:GetWidth()
    local os, us = owner:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if ns.PlainNum(cx) and ns.PlainNum(sw) and ns.PlainNum(os) and ns.PlainNum(us) and us > 0 then
        right = cx * os / us > sw * 0.55
    end
    f:ClearAllPoints()
    if right then
        f:SetPoint("TOPRIGHT", owner, "TOPLEFT", -16, 12)
    else
        f:SetPoint("TOPLEFT", owner, "TOPRIGHT", 16, 12)
    end
end

local function hideBlizzard(o)
    local tip = _G.GameTooltip
    if tip and o and tip:IsOwned(o) then tip:Hide() end
end

function LootTip.Refresh()
    if not owner or not entry then return end
    local tip = _G.GameTooltip
    if tip and shiftDown() and ns.PlainStr(entry.link) then
        tip:SetOwner(owner, UI.TipAnchor(owner, "SIDE"))
        tip:ClearLines()
        if pcall(tip.SetHyperlink, tip, entry.link) then
            panel:Hide()
            tip:Show()
            return
        end
    end
    hideBlizzard(owner)
    fill(entry)
    place()
    panel:Show()
end

function LootTip.Show(row, it)
    if not row or not it then return end
    if not panel then panel = build() end
    if owner and owner ~= row then hideBlizzard(owner) end
    if not owner then panel:RegisterEvent("MODIFIER_STATE_CHANGED") end
    owner, entry = row, it
    LootTip.Refresh()
end

function LootTip.IsOwned(row)
    return owner ~= nil and owner == row
end

-- Without a row it closes whichever is open.
function LootTip.Hide(row)
    if not owner or (row and row ~= owner) then return end
    local old = owner
    owner, entry = nil, nil
    panel:UnregisterEvent("MODIFIER_STATE_CHANGED")
    panel:Hide()
    hideBlizzard(old)
end
