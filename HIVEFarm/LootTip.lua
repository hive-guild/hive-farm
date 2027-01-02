-- LootTip.lua: WoW's item tooltip for the HUD loot list, with what the session makes of the item under it.
-- WoW builds the tooltip again when item data arrives late, so the lines hang on its post call. No events while hidden.
local _, ns = ...

local LootTip = {}
ns.LootTip = LootTip

local UI = ns.UI
local C = UI.COLOR
-- The same line WoW draws between the parts of a tooltip (TooltipDataRules.Separator)
local DIVIDER = "Interface\\Common\\UI-TooltipDivider-Transparent"
local DIVIDER_LOOK = {
    width = 200, height = 10,
    margin = { right = 2, top = -2, bottom = -2 },
    texCoords = { left = 0, right = 1, top = 0, bottom = 1 },
}

local events, owner, entry
local sourceNames
local added = false

-- Both loot lists show an offer that can change without changing the
-- item's value. Rebuild only the tooltip still owned by that row.
local offerRow, offerKey, offerGain, offerValue, redraw
function LootTip.Offer(row, key, refresh)
    local cand = ns.Disenchant.GetCandidate(key)
    offerRow, offerKey, redraw = row, key, refresh
    offerGain, offerValue = cand and cand.gain, cand and cand.deValue
    return cand
end

local function refreshOffer()
    if not offerRow then return end
    if not offerRow:IsVisible() or not _G.GameTooltip:IsOwned(offerRow) then
        offerRow = nil
        return
    end
    local cand = ns.Disenchant.GetCandidate(offerKey)
    if offerGain ~= (cand and cand.gain) or offerValue ~= (cand and cand.deValue) then redraw(offerRow) end
end
ns.On("DISENCHANT_UPDATED", refreshOffer)
ns.On("PRICES_UPDATED", refreshOffer)
ns.On("TRACKER_UPDATED", refreshOffer)

-- Price source code -> the name players know it by.
function LootTip.SourceNames()
    if not sourceNames then
        local L = ns.L
        sourceNames = {
            BBB = L.SRC_BBB_SCAN, BBBData = L.SRC_BBB_DATA,
            TSM = L.SRC_TSM, ATR = L.SRC_AUCTIONATOR, NF = L.SRC_NAOWH,
            GW = L.SRC_GOLDWRIGHT, AHDB = L.SRC_AHDB, AUC = L.SRC_AUCTIONEER, AUX = L.SRC_AUX, VND = L.SRC_CHIP_VND,
        }
    end
    return sourceNames
end

-- Where the price comes from, in the same words and colours as the session window. Third: it is the vendor's.
local function priceSource(it)
    local L, src = ns.L, it.source or "VND"
    if it.pendingQualityCheck then return L.PRICE_PENDING, C.amber end
    if (it.soldCount or 0) >= it.count then return L.SRC_CHIP_SOLD, C.okText end
    local rule = ns.Prices.GetEntryRule(it)
    local mode = rule and rule.mode
    if mode == "custom" or mode == "vendor" then
        local _, label, color = ns.UI.RuleLabel(mode, rule.sell, rule.copper)
        return label, color, mode == "vendor"
    elseif it.forcedVendor then
        return L.RULE_MODE_VENDOR, C.gold, true
    end
    local names = LootTip.SourceNames()
    local base = src:match("^(.-)%-DE$")
    if base then
        return names[base] and (L.DE_BTN_NAME .. " · " .. names[base]) or L.DE_BTN_NAME, C.arcane
    elseif src == "VND" then
        return L.SRC_CHIP_VND, C.text3, true
    end
    local name = names[src] or L.SRC_CHIP_AH
    if it.stale then return L.TIP_LOOT_STALE:format(name), C.amber end
    return name, C.text3
end

local function lastDrop(at)
    local L = ns.L
    if not ns.PlainNum(at) then return nil end
    local minutes = math.floor(math.max(0, ns.Now() - at) / 60)
    if minutes < 1 then return L.TIP_LOOT_NOW end
    if minutes < 60 then return L.TIP_LOOT_MINUTES:format(minutes) end
    return L.TIP_LOOT_HOURS:format(math.floor(minutes / 60))
end

-- Only worth a line when the session holds loot of more than one character.
local function looter(it)
    local characters = 0
    for _ in pairs(ns.db.session.looterNames or {}) do characters = characters + 1 end
    return (characters > 1 or it.legacyLoot) and ns.Tracker.LootCharacter(it) or nil
end

local function addLines(tip, it)
    local L = ns.L
    local count, sold = it.count or 0, it.soldCount or 0
    local total, unsold = it.totalValue or 0, count - sold
    local pending = it.pendingQualityCheck and true or false

    UI.TipSpacer(tip)
    if tip.AddTexture then pcall(tip.AddTexture, tip, DIVIDER, DIVIDER_LOOK) end
    UI.TipRow(tip, L.TIP_LOOT_VALUE, pending and "–" or ns.FormatCoins(total), C.gold,
        pending and C.text3 or UI.MoneyColor(total, true))
    local left = L.TIP_LOOT_COUNT:format(count)
    if count > 1 and unsold > 0 and not pending then
        left = unsold .. " × " .. ns.FormatCoins(it.unitValue or 0)
    end
    local last = lastDrop(it.lastAt)
    if last then left = left .. " · " .. last end
    local src, srcCol = priceSource(it)
    UI.TipRow(tip, left, src, C.text3, srcCol)
    if sold > 0 and unsold > 0 then
        UI.TipRow(tip, L.MERCHANT_SOLD:format(sold), ns.FormatCoins(it.soldCopper or 0), C.text3, C.okText)
    end
    local cand = LootTip.Offer(owner, it.key, LootTip.Refresh)
    if cand then UI.TipRow(tip, L.DE_BTN_NAME, "+" .. ns.FormatCoins(cand.gain), C.arcane, C.arcane) end
    local character = looter(it)
    if character then UI.TipRow(tip, L.LOOTED_BY, character, C.text3, C.text) end
    if it.id == ns.Prices.DEMONIC_RUNE_ID and it.source and it.source ~= "VND" and it.source ~= "CUSTOM"
        and not it.forcedVendor and not ns.Prices.GetEntryRule(it) then
        tip:AddLine(L.TIP_DEMONIC_RUNE_PROXY, C.text2[1], C.text2[2], C.text2[3], true)
    end
    added = true
end

local function onItem(tip)
    if owner and entry and tip == _G.GameTooltip and tip:IsOwned(owner) then addLines(tip, entry) end
end

local function build()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, _, key)
        if not ns.PlainStr(key) or (key ~= "LSHIFT" and key ~= "RSHIFT") then return end
        if LootTip.IsOwned(owner) then LootTip.Refresh() else LootTip.Hide() end
    end)
    local processor = _G.TooltipDataProcessor
    local kind = _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Item
    if processor and processor.AddTooltipPostCall and kind then processor.AddTooltipPostCall(kind, onItem) end
end

-- Beside the HUD, on the side with more room. The HUD has its own scale.
local function opensLeft()
    local cx, sw = owner:GetCenter(), UIParent:GetWidth()
    local os, us = owner:GetEffectiveScale(), UIParent:GetEffectiveScale()
    return ns.PlainNum(cx) and ns.PlainNum(sw) and ns.PlainNum(os) and ns.PlainNum(us) and us > 0
        and cx * os / us > sw * 0.55
end

local function open(tip)
    tip:SetOwner(owner, "ANCHOR_NONE")
    tip:ClearAllPoints()
    if opensLeft() then
        tip:SetPoint("TOPRIGHT", owner, "TOPLEFT", -16, 12)
    else
        tip:SetPoint("TOPLEFT", owner, "TOPRIGHT", 16, 12)
    end
    tip:ClearLines()
    -- Only this item, even with "always compare" on. WoW takes it back when the tooltip hides.
    tip.suppressAutomaticCompareItem = true
    added = false
end

local function hideTip(o)
    local tip = _G.GameTooltip
    if tip and o and tip:IsOwned(o) then tip:Hide() end
end

function LootTip.Refresh()
    local tip = _G.GameTooltip
    if not owner or not entry or not tip then return end
    open(tip)
    local shown = false
    if ns.PlainStr(entry.link) then
        -- At the vendor's price WoW's own price line would only say it twice.
        local _, _, vendor = priceSource(entry)
        local ok, res = pcall(tip.SetHyperlink, tip, entry.link, nil, nil, vendor or false)
        shown = ok and res ~= false and tip:IsOwned(owner)
    end
    if not shown then
        open(tip)
        tip:SetText(entry.name or "?", UI.QualityTextColor(entry.quality or 1))
    end
    if not added then addLines(tip, entry) end
    tip:Show()
end

function LootTip.Show(row, it)
    if not row or not it then return end
    if not events then build() end
    if owner and owner ~= row then hideTip(owner) end
    -- What you wear comes only with Shift held, and only a tooltip built anew asks for it.
    if not owner then events:RegisterEvent("MODIFIER_STATE_CHANGED") end
    owner, entry = row, it
    LootTip.Refresh()
end

function LootTip.IsOwned(row)
    return owner ~= nil and owner == row and _G.GameTooltip:IsOwned(row)
end

-- Without a row it closes whichever is open.
function LootTip.Hide(row)
    if not owner or (row and row ~= owner) then return end
    local old = owner
    owner, entry = nil, nil
    events:UnregisterEvent("MODIFIER_STATE_CHANGED")
    hideTip(old)
end
