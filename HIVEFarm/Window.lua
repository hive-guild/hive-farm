-- Window.lua: Slim, calm 4-tab HIVE Farm window (Session / Stats / Prices / HUD).
-- Pages are built on first use. All settings apply immediately.
local _, ns = ...

local Window = {}
ns.Window = Window

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5

local frame, body, pages, tabButtons, winDeBtn, statusPill, shareBtn
local activeTab = "session"
local built = false
local PLAY_HOVER_WIN = { 0.118, 0.302, 0.204 }

local function formatStatsMoney(copper, wholeStats)
    local c = copper or 0
    if wholeStats then
        local sign = c < 0 and -1 or 1
        local g = math.floor(math.abs(c) / 10000 + 0.5)
        return ns.FormatGold(sign * g * 10000, true)
    end
    if math.abs(c) >= 10000 then
        return ns.FormatGold(c, false)
    end
    return ns.FormatGold(c, true)
end

local SOURCE_NAMES = {
    tsm = "SRC_TSM",
    auctionator = "SRC_AUCTIONATOR",
    naowh = "SRC_NAOWH",
    goldwright = "SRC_GOLDWRIGHT",
    ahdb = "SRC_AHDB",
    auctioneer = "SRC_AUCTIONEER",
    aux = "SRC_AUX",
    vendor = "SRC_VENDOR",
}

-- Window geometry (content area = WIN_H - 45 topbar - 29 footer)
local WIN_W, WIN_H = 752, 548
local PAD = 16
local CONTENT_W = WIN_W - PAD * 2
local KPI_CELL_W = math.floor(CONTENT_W / 4)
local LEFT_W = 408
local RIGHT_W = CONTENT_W - LEFT_W - 24
local KPI_H = 80
local ROW_Y = -(14 + KPI_H + 10)
local LOWER_H = (WIN_H - 74) - 14 - KPI_H - 10 - PAD

-- Shared 2-column settings geometry (kastenfrei with 1px center divider)
local SET_LX, SET_LW = PAD, 332
local SET_DIV_X = SET_LX + SET_LW + 16
local SET_RX = SET_DIV_X + 16
local SET_RW = WIN_W - PAD - SET_RX

local function hideTip()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

local function ensureWinDeBtn()
    if winDeBtn then return winDeBtn end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return nil end
    if ns.Disenchant and ns.Disenchant.CreateSecureButton then
        winDeBtn = ns.Disenchant.CreateSecureButton("HIVEFarmWinDisenchantBtn", 96, 22)
    end
    return winDeBtn
end

-- Flat KPI strip cell: zero nested box frames, subtle obsidian wash, 1px column hairlines, calm uniform top/bottom rules
local function kpiCard(parent, i, title, valCol)
    local cellW = KPI_CELL_W
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(cellW, KPI_H)
    box:SetPoint("TOPLEFT", PAD + (i - 1) * cellW, -14)

    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(box)
    UI.SetColor(bg, C.stone, 0.50)

    if i > 1 then
        local vSep = box:CreateTexture(nil, "ARTWORK")
        vSep:SetPoint("TOPLEFT", 0, -10)
        vSep:SetPoint("BOTTOMLEFT", 0, 10)
        vSep:SetWidth(1)
        UI.SetColor(vSep, C.edge, 0.50)
    end

    local topRule = box:CreateTexture(nil, "ARTWORK")
    topRule:SetPoint("TOPLEFT", 0, 0)
    topRule:SetPoint("TOPRIGHT", 0, 0)
    topRule:SetHeight(1)
    UI.SetColor(topRule, C.edge, 0.45)

    local botRule = box:CreateTexture(nil, "ARTWORK")
    botRule:SetPoint("BOTTOMLEFT", 0, 0)
    botRule:SetPoint("BOTTOMRIGHT", 0, 0)
    botRule:SetHeight(1)
    UI.SetColor(botRule, C.edge, 0.60)

    local padL = (i == 1) and 10 or 14
    box.lbl = UI.Text(box, 14, C.text2, "strong")
    box.lbl:SetPoint("TOPLEFT", padL, -9)
    box.lbl:SetWidth(cellW - padL - 8)
    box.lbl:SetJustifyH("LEFT")
    box.lbl:SetWordWrap(false)
    box.lbl:SetText(title)

    box.val = UI.Text(box, 22, valCol, "num")
    box.val:SetPoint("TOPLEFT", padL, -28)

    box.sub = UI.Text(box, 13, C.text3, "body")
    box.sub:SetPoint("BOTTOMLEFT", padL, 9)
    box.sub:SetWidth(cellW - padL - 8)
    box.sub:SetJustifyH("LEFT")
    box.sub:SetWordWrap(false)
    return box
end

-- Flat section region directly on window obsidian (zero nested inner boxes): 12px icon + caps title + 1px hairline at y = -33
local function sectionCard(parent, w, h, title, iconName, iconTint)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(w, h)

    if iconName then
        local ico = UI.Unsnap(box:CreateTexture(nil, "ARTWORK"))
        ico:SetSize(12, 12)
        ico:SetPoint("TOPLEFT", 2, -11)
        ns.Media.SetIcon(ico, iconName)
        local tc = iconTint or C.text3
        ico:SetVertexColor(tc[1], tc[2], tc[3], 0.92)
        box.headIcon = ico
    end

    box.head = UI.Text(box, 15, C.text, "strong")
    if box.headIcon then
        box.head:SetPoint("LEFT", box.headIcon, "RIGHT", 6, 0)
    else
        box.head:SetPoint("TOPLEFT", 2, -11)
    end
    box.head:SetJustifyH("LEFT")
    box.head:SetWordWrap(false)
    if title then box.head:SetText(title) end

    local div = box:CreateTexture(nil, "ARTWORK")
    div:SetPoint("TOPLEFT", 0, -33)
    div:SetPoint("TOPRIGHT", 0, -33)
    div:SetHeight(1)
    UI.SetColor(div, C.edge, 0.55)
    return box
end

local function groupHeading(parent, x, y, title, iconName, iconTint)
    local ico = UI.Unsnap(parent:CreateTexture(nil, "ARTWORK"))
    ico:SetSize(12, 12)
    ico:SetPoint("TOPLEFT", x, y - 1)
    ns.Media.SetIcon(ico, iconName)
    local tc = iconTint or C.text3
    ico:SetVertexColor(tc[1], tc[2], tc[3], 0.92)
    local lbl = UI.Text(parent, 15, C.text, "strong")
    lbl:SetPoint("LEFT", ico, "RIGHT", 6, 0)
    lbl:SetText(title)
    return lbl, ico
end

local function addGroupRule(parent, x, y, w)
    local r = parent:CreateTexture(nil, "ARTWORK")
    r:SetPoint("TOPLEFT", x, y)
    r:SetSize(w, 1)
    UI.SetColor(r, C.edge, 0.55)
    return r
end

local function addCenterDivider(parent)
    local d = parent:CreateTexture(nil, "ARTWORK")
    d:SetPoint("TOPLEFT", SET_DIV_X, -14)
    d:SetPoint("BOTTOMLEFT", SET_DIV_X, 14)
    d:SetWidth(1)
    UI.SetColor(d, C.edge, 0.45)
    return d
end

-- The recent list shares a single line with both a timer and a gold value.
-- Leave names in the history and in the hover text exactly as the client sent them.
local shortRunNames = {
    ["Die Schwarzschlundfeste"] = "Schwarzschlundfeste",
    ["Der Tempel von Atal'Hakkar"] = "Versunkener Tempel",
    ["The Temple of Atal'Hakkar"] = "Sunken Temple",
    ["Excavation Site: Wetlands"] = "Excavation Site",
    ["Ausgrabungsstätte: Sumpfland"] = "Ausgrabungsstätte",
}

local function buildSessionTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    local confirmNewUntil = 0
    local confirmBest, confirmBestUntil
    local lootOffset = 0
    local runsMode = "recent"
    local recentOffset = 0
    local sc = {}
    local fullSrcMap = {
        TSM = L.SRC_TSM, ATR = L.SRC_AUCTIONATOR, NF = L.SRC_NAOWH,
        GW = L.SRC_GOLDWRIGHT, AHDB = L.SRC_AHDB, AUC = L.SRC_AUCTIONEER, AUX = L.SRC_AUX, VND = L.SRC_CHIP_VND,
    }

    -- 4 KPI cards across top (flat obsidian strip with subtle 1px hairlines)
    p.kpis = {}
    local kpiDefs = {
        { L.KPI_GPH,   C.gold },
        { L.KPI_SESSION, C.text },
        { L.GOLD_RECEIVED, C.okText },
        { L.KPI_TIME,  C.text },
    }
    for i = 1, 4 do
        local box = kpiCard(p, i, kpiDefs[i][1], kpiDefs[i][2])
        if i == 1 then
            box.unit = UI.Text(box, 13, C.text3, "strong")
            box.unit:SetPoint("BOTTOMLEFT", box.val, "BOTTOMRIGHT", 2, 2)
            box.unit:SetText(L.GPH_SUFFIX)
        end
        if i == 1 or i == 2 or i == 3 then
            box:EnableMouse(true)
            box:SetScript("OnEnter", function(self)
                local tip = _G.GameTooltip
                if not tip then return end
                local st = ns.Tracker.GetStats()
                tip:SetOwner(self, UI.TipAnchor(self))
                tip:ClearLines()
                if i ~= 3 then UI.TipHeader(tip, L.KPI_SESSION, C.gold) end
                UI.AddReceipts(tip, st)
                if i ~= 3 then
                    UI.TipSpacer(tip)
                    UI.TipRow(tip, L.STATS_CONFIRMED, ns.FormatGold(st.confirmed), C.text2, C.okText)
                    if st.ahEstCopper > 0 then
                        UI.TipRow(tip, L.STATS_AH_EST, ns.FormatGold(st.ahEstCopper), C.text2, C.goldCoin)
                        if (st.demonicRuneCopper or 0) > 0 then
                            UI.TipRow(tip, L.TIP_DEMONIC_RUNE_INCL:format(st.demonicRuneCount or 0),
                                ns.FormatGold(st.demonicRuneCopper), C.text3, C.goldCoin)
                        end
                    end
                    local cfg = ns.db.prices
                    if cfg.deductRepairs and st.repairCopper > 0 then
                        UI.TipRow(tip, L.REPAIRS, ns.FormatGold(-st.repairCopper), C.text2, C.amber)
                    end
                    if cfg.deductConsumables and st.consumableCopper > 0 then
                        UI.TipRow(tip, L.CONSUMABLES, ns.FormatGold(-st.consumableCopper), C.text2, C.amber)
                    end
                    UI.TipRow(tip, L.NET_VALUE, ns.FormatGold(st.net), C.text2, UI.MoneyColor(st.net, true))
                end
                if st.pendingCount > 0 then UI.TipRow(tip, L.PRICE_PENDING, tostring(st.pendingCount), C.text2, C.amber) end
                UI.TipSpacer(tip)
                tip:AddLine(i == 3 and L.TIP_RECEIVED or L.TIP_CONFIRMED, C.text2[1], C.text2[2], C.text2[3], true)
                if i == 3 and st.ahEstCopper > 0 then
                    tip:AddLine(L.STATS_FOOTNOTE, C.text3[1], C.text3[2], C.text3[3], true)
                end
                tip:Show()
            end)
            box:SetScript("OnLeave", hideTip)
        elseif i == 4 then
            box.dot = box:CreateTexture(nil, "ARTWORK")
            box.dot:SetSize(6, 6)
            box.dot:SetPoint("BOTTOMLEFT", 12, 10)
            UI.SetColor(box.dot, C.textDim, 1)
            box.sub:ClearAllPoints()
            box.sub:SetPoint("LEFT", box.dot, "RIGHT", 6, 0)
            box.sub:SetWidth(KPI_CELL_W - 34)
        end
        p.kpis[i] = box
    end

    -- Left: Looted Items list (10 scrollable zebra rows + quiet footer, flat on obsidian)
    local LOOT_ROWS = 9
    local lootBox = sectionCard(p, LEFT_W, LOWER_H, L.SEC_LOOT, "bag", C.gold)
    lootBox:SetPoint("TOPLEFT", PAD, ROW_Y)
    lootBox:EnableMouse(true)
    if lootBox.EnableMouseWheel then lootBox:EnableMouseWheel(true) end
    lootBox:SetScript("OnMouseWheel", function(_, delta)
        local nItems = sc.sortedCount or #ns.Tracker.GetSortedItems()
        local maxOff = math.max(0, nItems - LOOT_ROWS)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, lootOffset + step))
        if nextOff ~= lootOffset then
            lootOffset = nextOff
            p:Refresh()
        end
    end)
    p.lootBox = lootBox

    -- Subtle 1px vertical hairline separating Loot column from Instance/Goal column
    local colDiv = p:CreateTexture(nil, "ARTWORK")
    colDiv:SetPoint("TOPLEFT", PAD + LEFT_W + 12, ROW_Y - 6)
    colDiv:SetSize(1, LOWER_H - 12)
    UI.SetColor(colDiv, C.edge, 0.45)

    local function showWinNewTip(self)
        local tip = _G.GameTooltip
        if not tip then return end
        local now = ns.Now()
        local st = ns.Tracker.GetStats(now)
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.BTN_NEW_SESSION, C.gold)
        if st.hasData then
            UI.TipRow(tip, L.TIP_NEW_CURRENT,
                ("%s · %s"):format(ns.FormatGold(st.gross, true), ns.FormatDuration(st.elapsed, true)),
                C.text2, C.text)
            UI.TipSpacer(tip)
        end
        local confirm = now < confirmNewUntil
        tip:AddLine(confirm and L.TIP_NEW_CONFIRM or L.TIP_NEW_SESSION,
            confirm and C.emberRim[1] or C.text2[1],
            confirm and C.emberRim[2] or C.text2[2],
            confirm and C.emberRim[3] or C.text2[3], true)
        tip:Show()
    end

    local confirmSession
    function p:RequestNew()
        if not ns.Tracker.GetStats().hasData then return end
        confirmSession, confirmNewUntil = ns.db.session, ns.Now() + 4
        p:Refresh()
        C_Timer.After(4.1, function() if p:IsVisible() then p:Refresh() end end)
    end
    p:SetScript("OnHide", function()
        confirmSession, confirmNewUntil = nil, 0
        confirmBest = nil
    end)
    p.newBtn = UI.ActionButton(lootBox, 86, 24, "clear", L.BTN_NEW_SHORT, "stone", function(self)
        if confirmSession ~= ns.db.session or ns.Now() >= confirmNewUntil then
            p:RequestNew()
            if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then showWinNewTip(self) end
            return
        end
        confirmSession = nil
        confirmNewUntil = 0
        ns.Tracker.ResetSession(false)
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            showWinNewTip(self)
        end
        ns.Print(L.MSG_SESSION_RESET)
    end)
    p.newBtn:SetPoint("TOPRIGHT", 0, -6)
    p.newBtn:HookScript("OnEnter", showWinNewTip)
    p.newBtn:HookScript("OnLeave", hideTip)

    p.playBtn = UI.ActionButton(lootBox, 90, 24, "play", L.BTN_START, "stone", function()
        confirmNewUntil = 0
        ns.Tracker.TogglePause()
    end)
    p.playBtn:SetPoint("RIGHT", p.newBtn, "LEFT", -5, 0)

    -- Non-secure slot for UIParent-parented 1-click Disenchant overlay (zero combat taint)
    p.deSlot = CreateFrame("Frame", nil, lootBox)
    p.deSlot:SetSize(96, 22)
    p.deSlot:SetPoint("RIGHT", p.playBtn, "LEFT", -5, 0)
    p.deSlot:Hide()

    p.lootEmptyIco = UI.Unsnap(lootBox:CreateTexture(nil, "ARTWORK"))
    p.lootEmptyIco:SetSize(28, 28)
    p.lootEmptyIco:SetPoint("CENTER", 0, 12)
    ns.Media.SetIcon(p.lootEmptyIco, "bag")
    p.lootEmptyIco:SetVertexColor(C.textDim[1], C.textDim[2], C.textDim[3], 0.45)

    p.lootEmpty = UI.Hint(lootBox, 14, C.text2)
    p.lootEmpty:SetPoint("TOP", p.lootEmptyIco, "BOTTOM", 0, -10)
    p.lootEmpty:SetWidth(LEFT_W - 60)
    p.lootEmpty:SetJustifyH("CENTER")
    p.lootEmpty:SetText(L.NO_LOOT_YET)

    -- At rest, name the menu that holds every option. Follow the hovered item
    -- when a click changes its price, the row changes, or a sale is confirmed.
    local function lootHints(it)
        local entryRule = ns.Prices.GetEntryRule(it)
        local permanent = entryRule ~= nil and entryRule.mode == "vendor" and entryRule.sell
        local meta = it and ns.Prices.GetItemMeta(it.link, it.id) or nil
        local unsellable = meta ~= nil and not ns.Prices.CanUseSellRule(meta, it and it.id)
        local clampedClear = entryRule ~= nil and entryRule.mode == "vendor" and not permanent and unsellable
        local hasAnyRule = entryRule ~= nil
        local sold = it and it.soldCount == it.count and it.count > 0
        local action = not hasAnyRule and not sold and (it and it.forcedVendor and L.TIP_ACT_VENDOR_AUTO or L.TIP_ACT_VENDOR_SESSION)
        local rule = permanent and L.TIP_ACT_VENDOR_CLEAR
            or (clampedClear and L.TIP_ACT_VENDOR_RULE_CLEAR)
            or (unsellable and L.TIP_ACT_VENDOR_RULE)
            or (sold and L.TIP_ACT_VENDOR_FUTURE or L.TIP_ACT_VENDOR_PERM)
        if it and it.ambiguousVariant then rule = L.TIP_RULE_UNCLEAR end
        local ruleDesc = L.LOOT_RULE_PRICE
        if entryRule and not permanent then
            if entryRule.mode == "market" then
                ruleDesc = L.RULE_MODE_MARKET
            elseif entryRule.mode == "vendor" then
                ruleDesc = L.RULE_MODE_VENDOR
            elseif entryRule.mode == "custom" then
                ruleDesc = (entryRule.copper or 0) == 0 and L.RULE_MODE_IGNORE or L.RULE_MODE_CUSTOM
            end
        end
        if it then
            p.lootKey:SetText(action and L.TIP_KEY_LCLICK or L.LOOT_PRICE)
            p.lootHint:SetText(action or (sold and L.LOOT_SOLD_PRICE or ruleDesc))
        else
            p.lootKey:SetText(L.TIP_KEY_RCLICK)
            p.lootHint:SetText(L.TIP_ACT_PRICE_MENU)
        end
        p.ruleHint:SetText(rule)
        return action, rule, permanent, entryRule
    end

    p.lootRows = {}
    for i = 1, LOOT_ROWS do
        local r = CreateFrame("Button", nil, lootBox)
        r:SetSize(LEFT_W, 30)
        r:SetPoint("TOPLEFT", 0, -38 - (i - 1) * 30)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        r.zebra = r:CreateTexture(nil, "BACKGROUND")
        r.zebra:SetAllPoints(r)
        UI.SetColor(r.zebra, C.stone, (i % 2 == 1) and 0.48 or 0)

        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        r.icon = UI.ItemIcon(r, 20)
        r.icon:SetPoint("LEFT", 6, 0)

        r.val = UI.Text(r, 13, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", -6, 0)
        r.val:SetWidth(72)
        r.val:SetJustifyH("RIGHT")

        r.srcBadge = CreateFrame("Frame", nil, r)
        r.srcBadge:SetSize(64, 18)
        r.srcBadge:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
        r.srcBg = r.srcBadge:CreateTexture(nil, "BACKGROUND")
        r.srcBg:SetAllPoints(r.srcBadge)
        UI.SetColor(r.srcBg, C.stone2, 0)
        r.srcBorder = UI.Border(r.srcBadge, C.edge, 0)
        r.src = UI.Text(r.srcBadge, 12, C.text3, "caps")
        r.src:SetPoint("CENTER", 0, 0)

        r.qty = UI.Text(r, 13, C.text3, "num")
        r.qty:SetPoint("RIGHT", r.srcBadge, "LEFT", -6, 0)
        r.qty:SetWidth(36)
        r.qty:SetJustifyH("RIGHT")

        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r.srcBadge, "LEFT", -6, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetHeight(30)
        r.name:SetWordWrap(true)
        if r.name.SetMaxLines then r.name:SetMaxLines(2) end

        function r:ShowLootTip()
            UI.SetColor(self.hl, C.stone2, 0.95)
            local action, rule, permanent, entryRule = lootHints(self._entry)
            local tip = _G.GameTooltip
            if tip and self._entry then
                local it = self._entry
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                if it.link and tip.SetHyperlink then
                    pcall(tip.SetHyperlink, tip, it.link)
                else
                    tip:SetText(it.name or "Item")
                end
                UI.TipSpacer(tip)
                UI.TipHeader(tip, L.TIP_VALUATION, C.gold, self._tipSrc or self._badgeTxt or L.SRC_CHIP_VND, self._badgeCol or C.text3)
                if self._isRuneProxy then
                    tip:AddLine(L.TIP_DEMONIC_RUNE_PROXY, C.text2[1], C.text2[2], C.text2[3], true)
                end
                local character = ns.Tracker.LootCharacter(it)
                if character then UI.TipRow(tip, L.LOOTED_BY, character) end
                if (it.soldCount or 0) > 0 then
                    UI.TipRow(tip, L.MERCHANT_SOLD:format(it.soldCount), ns.FormatGold(it.soldCopper, true), C.text2, C.okText)
                end
                local cand = ns.Disenchant.GetCandidate(it.key)
                if cand then
                    UI.TipRow(tip, L.DE_BTN_NAME,
                        ("+%s (%s / %s)"):format(
                            ns.FormatGold(cand.gain, true),
                            ns.FormatGold(cand.deValue, true),
                            ns.FormatGold(cand.altValue, true)
                        ), C.arcane, C.arcane)
                end
                if permanent then
                    tip:AddLine(L.TIP_PERM_VENDOR_ACTIVE, C.amber[1], C.amber[2], C.amber[3], true)
                elseif entryRule and entryRule.mode == "vendor" then
                    tip:AddLine(L.TIP_VENDOR_RULE_ACTIVE, C.gold[1], C.gold[2], C.gold[3], true)
                elseif entryRule and entryRule.mode == "market" then
                    tip:AddLine(L.TIP_MARKET_RULE_ACTIVE, C.sky[1], C.sky[2], C.sky[3], true)
                elseif entryRule and entryRule.mode == "custom" then
                    local note = (entryRule.copper or 0) == 0 and L.TIP_IGNORE_RULE_ACTIVE or L.TIP_CUSTOM_RULE_ACTIVE
                    local nc = (entryRule.copper or 0) == 0 and C.text2 or C.sky
                    tip:AddLine(note, nc[1], nc[2], nc[3], true)
                elseif action then
                    tip:AddLine(L.TIP_VENDOR_SCOPE, C.text2[1], C.text2[2], C.text2[3], true)
                end
                UI.TipSpacer(tip)
                if action then UI.TipHint(tip, L.TIP_KEY_LCLICK, action) end
                UI.TipHint(tip, L.TIP_KEY_SHIFT, rule)
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_PRICE_MENU)
                tip:Show()
            end
        end
        r:SetScript("OnEnter", r.ShowLootTip)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            lootHints()
            hideTip()
        end)
        r:SetScript("OnMouseDown", function(self)
            self.pressedItem, self.pressedSession = self._entry, ns.db.session
        end)
        r:SetScript("OnClick", function(self, btn)
            local item, session = self.pressedItem, self.pressedSession
            self.pressedItem, self.pressedSession = nil, nil
            if not self._entry or (session and (session ~= ns.db.session or item ~= self._entry)) then return end
            if btn == "RightButton" then
                if ns.ItemRules and ns.ItemRules.ShowPopover then
                    ns.ItemRules.ShowPopover(self, {
                        id = self._entry.id,
                        key = self._entry.key,
                        link = self._entry.link,
                        name = self._entry.name,
                        quality = self._entry.quality,
                        icon = self._entry.icon,
                        vendorPrice = self._entry.vendorPrice,
                        ambiguousVariant = self._entry.ambiguousVariant,
                        entry = self._entry,
                        session = ns.db.session,
                    }, false)
                end
            elseif type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                local _, err = ns.Tracker.ToggleVendorOverride(self._entry.key, self._entry.id)
                if err and ns.Print then
                    local msg = err == "loading" and L.MSG_PRICE_RULE_LOADING
                        or err == "ambiguous" and L.TIP_RULE_UNCLEAR
                        or nil
                    if msg then ns.Print(msg) end
                end
            elseif (self._entry.soldCount or 0) < self._entry.count and not ns.Prices.GetEntryRule(self._entry) then
                ns.Tracker.ToggleForceVendorItem(self._entry.key)
            end
        end)
        p.lootRows[i] = r
    end

    local lootFoot = CreateFrame("Frame", nil, lootBox)
    lootFoot:SetPoint("BOTTOMLEFT", 0, 0)
    lootFoot:SetPoint("BOTTOMRIGHT", 0, 0)
    lootFoot:SetHeight(40)
    local lootFootDiv = lootFoot:CreateTexture(nil, "ARTWORK")
    lootFootDiv:SetPoint("TOPLEFT", 0, 0)
    lootFootDiv:SetPoint("TOPRIGHT", 0, 0)
    lootFootDiv:SetHeight(1)
    UI.SetColor(lootFootDiv, C.edge, 0.55)

    p.lootCount = UI.Text(lootFoot, 12, C.text3, "num")
    p.lootCount:SetPoint("LEFT", 2, -1)
    p.lootKey = UI.Text(lootFoot, 12, C.text2, "strong")
    p.lootKey:SetPoint("LEFT", 87, 7)
    p.lootHint = UI.Hint(lootFoot, 12)
    p.lootHint:SetPoint("LEFT", 163, 7)
    local ruleKey = UI.Text(lootFoot, 12, C.text2, "strong")
    ruleKey:SetPoint("LEFT", 87, -10)
    ruleKey:SetText(L.TIP_KEY_SHIFT)
    p.ruleHint = UI.Hint(lootFoot, 12)
    p.ruleHint:SetPoint("LEFT", 163, -10)
    lootHints()

    -- Right Top: 5/h Lockouts + 1-Click Reset
    local LOCK_H, PB_H, GAP = 192, 112, 8
    local lockBox = sectionCard(p, RIGHT_W, LOCK_H, nil, "dungeon", C.gold)
    lockBox:SetPoint("TOPRIGHT", -PAD, ROW_Y)
    p.lockHead = lockBox.head
    lockBox:EnableMouse(true)
    lockBox:SetScript("OnEnter", function(self) ns.Lockouts.ShowLockoutTooltip(self) end)
    lockBox:SetScript("OnLeave", hideTip)

    -- Borderless status-colored 4/5 counter directly in section header (zero nested inner box)
    p.lockCount = UI.Text(lockBox, 12, C.text2, "num")
    p.lockCount:SetPoint("TOPRIGHT", -2, -11)

    local slotW = RIGHT_W
    p.visitsEmpty = UI.Hint(lockBox)
    p.visitsEmpty:SetPoint("CENTER", lockBox, "CENTER", 0, 3)
    p.visitsEmpty:SetWidth(slotW - 32)
    p.visitsEmpty:SetJustifyH("CENTER")
    p.visitsEmpty:SetWordWrap(true)
    p.slotRows = {}
    for i = 1, CAP do
        local r = CreateFrame("Frame", nil, lockBox)
        r:SetSize(slotW, 21)
        r:SetPoint("TOPLEFT", 0, -38 - (i - 1) * 23)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.stone, 0.65)
        r.fill = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.fill:SetPoint("TOPLEFT", 2, 0)
        r.fill:SetPoint("BOTTOMLEFT", 2, 0)
        r.fill:Hide()
        r.bar = r:CreateTexture(nil, "ARTWORK")
        r.bar:SetSize(2, 21)
        r.bar:SetPoint("LEFT", 0, 0)
        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", 9, 0)
        r.name:SetWidth(slotW - 68)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.timer = UI.Text(r, 13, C.text2, "num")
        r.timer:SetPoint("RIGHT", -7, 0)
        p.slotRows[i] = r
    end

    p.resetBtn = UI.ActionButton(lockBox, slotW, 26, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    p.resetBtn:SetPoint("BOTTOMLEFT", 0, 7)
    p.resetBtn:SetPalette(C.emberBg, C.emberSol, C.emberSol, C.emberRim, C.text, C.emberRim, 0.85)
    p.resetBtn:HookScript("OnEnter", function(self) ns.Lockouts.ResetTooltip(self) end)
    p.resetBtn:HookScript("OnLeave", hideTip)

    -- Right Middle: Runs (Best times | Recent runs) with 18x18 boss portraits
    local pbBox = sectionCard(p, RIGHT_W, PB_H, L.SEC_RUNS, "trophy", C.gold)
    pbBox:SetPoint("TOPRIGHT", -PAD, ROW_Y - LOCK_H - GAP)
    pbBox:EnableMouse(true)
    if pbBox.EnableMouseWheel then pbBox:EnableMouseWheel(true) end
    pbBox:SetScript("OnMouseWheel", function(_, delta)
        local nRuns = sc.runsCount or #(runsMode == "recent" and ns.Tracker.GetRunHistory() or ns.Tracker.GetBestRuns())
        local maxOff = math.max(0, nRuns - 3)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, recentOffset + step))
        if nextOff ~= recentOffset then
            confirmBest = nil
            recentOffset = nextOff
            p:Refresh()
        end
    end)

    p.runsSeg = UI.Segmented(pbBox, 158, 24, {
        { value = "best",   label = L.RUNS_TAB_BEST },
        { value = "recent", label = L.RUNS_TAB_RECENT },
    }, function() return runsMode end, function(v)
        runsMode = (v == "recent") and "recent" or "best"
        recentOffset, confirmBest = 0, nil
        p:Refresh()
    end, "stone")
    p.runsSeg:SetPoint("TOPRIGHT", 0, -5)

    function p.SetRunsView(mode)
        runsMode = (mode == "recent") and "recent" or "best"
        recentOffset, confirmBest = 0, nil
        if p.runsSeg and p.runsSeg.Sync then p.runsSeg:Sync() end
        p:Refresh()
    end

    p.pbEmpty = UI.Hint(pbBox)
    p.pbEmpty:SetPoint("TOPLEFT", 2, -42)
    p.pbEmpty:SetWidth(slotW - 4)
    p.pbEmpty:SetJustifyH("LEFT")
    p.pbEmpty:SetText(L.NO_RUNS_YET)

    p.pbRows = {}
    for i = 1, 3 do
        local r = CreateFrame("Button", nil, pbBox)
        r:SetSize(slotW, 23)
        r:SetPoint("TOPLEFT", 0, -37 - (i - 1) * 24)
        r:EnableMouse(true)
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp") end
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        -- Separate non-TRILINEAR portrait texture vs addon vector fallback
        r.bossKey = r:CreateTexture(nil, "BORDER")
        r.bossKey:SetSize(20, 20)
        r.bossKey:SetPoint("LEFT", 2, 0)
        r.bossKey:SetColorTexture(0, 0, 0, 0.90)
        r.bossKey:Hide()

        r.bossIco = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.bossIco:SetSize(18, 18)
        r.bossIco:SetPoint("CENTER", r.bossKey, "CENTER", 0, 0)
        r.bossIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.bossIco:Hide()

        r.vecIco = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.vecIco:SetSize(12, 12)
        r.vecIco:SetPoint("CENTER", r.bossKey, "CENTER", 0, 0)
        ns.Media.SetIcon(r.vecIco, "dungeon")
        r.vecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.95)
        r.vecIco:Hide()

        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", r.bossKey, "RIGHT", 6, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.gold = UI.Text(r, 13, C.goldCoin, "num")
        r.gold:SetPoint("RIGHT", -4, 0)
        r.gold:SetWidth(72)
        r.gold:SetJustifyH("RIGHT")
        r.gold:Hide()

        r.best = UI.Text(r, 13, C.gold, "num")
        r.best:SetPoint("RIGHT", -24, 0)
        r.name:SetPoint("RIGHT", r.best, "LEFT", -6, 0)

        local function bestTip(btn)
            local tip = _G.GameTooltip
            if not tip or not r._best then return end
            local armed = confirmBest == r._best and ns.Now() < confirmBestUntil
            tip:SetOwner(btn, UI.TipAnchor(btn))
            tip:ClearLines()
            UI.TipHeader(tip, armed and L.BTN_CONFIRM or L.TIP_CLEAR_BEST, armed and C.emberRim or C.text)
            tip:AddLine(r._best.name or "", C.gold[1], C.gold[2], C.gold[3])
            if armed then tip:AddLine(L.TIP_CLEAR_SPOT_CONFIRM, C.text2[1], C.text2[2], C.text2[3]) end
            tip:Show()
        end
        r.del = UI.IconButton(r, 18, "close", C.edge2, C.emberRim, function(btn)
            if not r._best then return end
            if confirmBest == r._best and ns.Now() < confirmBestUntil then
                confirmBest = nil
                hideTip()
                ns.Tracker.ClearBestRun(r._key)
                return
            end
            confirmBest, confirmBestUntil = r._best, ns.Now() + 4
            p:Refresh()
            bestTip(btn)
            C_Timer.After(4.1, function()
                if not p:IsVisible() or not confirmBest or ns.Now() < confirmBestUntil then return end
                confirmBest = nil
                p:Refresh()
                if _G.GameTooltip and _G.GameTooltip:IsOwned(btn) then bestTip(btn) end
            end)
        end, true)
        r.del:SetPoint("RIGHT", -2, 0)
        r.del:HookScript("OnEnter", function(self)
            UI.SetColor(r.hl, C.stone2, 0.75)
            bestTip(self)
        end)
        r.del:HookScript("OnLeave", function()
            local armed = confirmBest and confirmBest == r._best and ns.Now() < confirmBestUntil
            UI.SetColor(r.hl, C.emberBg, armed and 0.65 or 0)
            hideTip()
        end)
        r:SetScript("OnClick", function(self)
            if not self._recent then return end
            local shift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
            if shift then ns.Tracker.ShareSummary(nil, "run", self._recent) end
        end)
        r:SetScript("OnEnter", function(self)
            UI.SetColor(self.hl, C.stone2, 0.75)
            local tip = _G.GameTooltip
            if not tip then return end
            local rec = self._recent
            if rec then
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                local zTex = ns.Media.ZoneIcon(rec.name, rec.key)
                local rightTag = rec.isNewPB and L.NEW_PB or rec.char
                local rightCol = rec.isNewPB and C.okText or C.text3
                UI.TipHeader(tip, rec.name or "Instance", C.gold, rightTag, rightCol, zTex, zTex ~= nil)
                UI.TipRow(tip, L.RUN_TIP_DURATION, ns.FormatDuration(rec.duration), C.text2, C.text)
                if ns.PlainNum(rec.delta) then
                    local dCol = (rec.delta <= 0) and C.okText or C.amber
                    UI.TipRow(tip, L.RUN_TIP_DELTA, ns.FormatDelta(rec.delta), C.text2, dCol)
                elseif ns.PlainNum(rec.pb) then
                    UI.TipRow(tip, L.RUN_TIP_BEST, ns.FormatDuration(rec.pb), C.text2, C.gold)
                end
                ns.RunReview.AddValue(tip, rec)
                ns.RunReview.AddTypical(tip, rec.key)
                if rec.isNewPB and rec.char then
                    UI.TipRow(tip, L.RUN_TIP_CHAR, rec.char, C.text2, C.text2)
                end
                UI.TipSpacer(tip)
                local chan = ns.Tracker.ResolveShareChannel(nil)
                local chanTxt = ns.Tracker.ShareChannelLabel(chan)
                UI.TipHint(tip, L.TIP_KEY_SHIFT, ("%s (%s)"):format(L.SHARE_ACT_THIS_RUN, chanTxt))
                tip:Show()
            elseif self._best then
                local b = self._best
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                local zTex = ns.Media.ZoneIcon(b.name, b.key)
                UI.TipHeader(tip, b.name or "Instance", C.gold, nil, nil, zTex, zTex ~= nil)
                UI.TipRow(tip, L.RUN_TIP_BEST, ns.FormatDuration(b.bestSec), C.text2, C.gold)
                ns.RunReview.AddTypical(tip, b.key)
                if b.count and b.count > 0 and b.totalSec then
                    local avg = math.floor(b.totalSec / b.count + 0.5)
                    UI.TipRow(tip, L.TIP_RUN_AVG:format(b.count), ns.FormatDuration(avg), C.text2, C.text)
                end
                tip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            hideTip()
        end)
        p.pbRows[i] = r
    end

    -- Right Bottom: Compact Gold Goal input (0 / empty = off) + 2px progress bar
    local goalBox = CreateFrame("Frame", nil, p)
    local goalH = LOWER_H - LOCK_H - PB_H - GAP * 2
    goalBox:SetSize(RIGHT_W, goalH)
    goalBox:SetPoint("TOPRIGHT", -PAD, ROW_Y - LOCK_H - PB_H - GAP * 2)

    local goalTopRule = goalBox:CreateTexture(nil, "ARTWORK")
    goalTopRule:SetPoint("TOPLEFT", 0, 0)
    goalTopRule:SetPoint("TOPRIGHT", 0, 0)
    goalTopRule:SetHeight(1)
    UI.SetColor(goalTopRule, C.edge, 0.55)

    local goalFill = goalBox:CreateTexture(nil, "ARTWORK")
    goalFill:SetPoint("BOTTOMLEFT", 0, 0)
    goalFill:SetHeight(2)
    goalFill:Hide()
    p.goalFill = goalFill

    local goalIco = UI.Unsnap(goalBox:CreateTexture(nil, "ARTWORK"))
    goalIco:SetSize(13, 13)
    goalIco:SetPoint("LEFT", 2, 0)
    ns.Media.SetIcon(goalIco, "target")
    goalIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

    local goalLbl = UI.Text(goalBox, 12, C.text2, "caps")
    goalLbl:SetPoint("LEFT", goalIco, "RIGHT", 7, 0)
    goalLbl:SetText(ns.Upper(L.GOLD_GOAL_LABEL))

    p.goalEta = UI.Text(goalBox, 12, C.text2, "num")
    p.goalEta:SetPoint("LEFT", goalLbl, "RIGHT", 10, 0)
    local goalMinutes
    local function syncGoalEta(total, gph)
        local minutes = ns.GoalMinutes(total, gph)
        if minutes == goalMinutes then return end
        goalMinutes = minutes
        p.goalEta:SetText(minutes and "~" .. ns.FormatMinutes(minutes) or "")
    end

    local goalUnit = UI.Text(goalBox, 13, C.gold, "strong")
    goalUnit:SetPoint("RIGHT", -2, 0)
    goalUnit:SetText("g")

    local eb = CreateFrame("EditBox", "HIVEFarmGoldGoalInput", goalBox)
    eb:SetSize(84, 20)
    eb:SetPoint("RIGHT", goalUnit, "LEFT", -5, 0)
    if eb.SetAutoFocus then eb:SetAutoFocus(false) end
    if eb.SetNumeric then eb:SetNumeric(true) end
    if eb.SetMaxLetters then eb:SetMaxLetters(6) end
    if eb.SetTextInsets then eb:SetTextInsets(6, 7, 0, 0) end
    eb:SetJustifyH("RIGHT")
    ns.Media.SetFont(eb, 13, "num")
    eb:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    local ebBg = eb:CreateTexture(nil, "BACKGROUND")
    ebBg:SetAllPoints(eb)
    UI.SetColor(ebBg, C.void, 0.95)
    local ebBorder = UI.Border(eb, C.edge2, 0.95)

    local ebHint = UI.Hint(eb, 12)
    ebHint:SetPoint("RIGHT", eb, "RIGHT", -7, 0)
    ebHint:SetText(L.GOAL_OFF)
    local function syncHint()
        local txt = eb.GetText and eb:GetText() or ""
        local focused = eb.HasFocus and eb:HasFocus()
        ebHint:SetShown((txt == nil or txt == "") and not focused)
    end

    local function commitGoal(self)
        local v = ns.SetGoldGoal(self:GetText())
        self:SetText(v > 0 and tostring(v) or "")
    end

    eb:SetScript("OnEditFocusGained", function()
        ebBorder:SetColor(C.gold, 0.95)
        ebHint:Hide()
    end)
    eb:SetScript("OnEditFocusLost", function(self)
        ebBorder:SetColor(C.edge2, 0.95)
        commitGoal(self)
        syncHint()
    end)
    eb:SetScript("OnEnterPressed", function(self)
        commitGoal(self)
        if self.ClearFocus then self:ClearFocus() end
    end)
    eb:SetScript("OnEscapePressed", function(self)
        local cur = (ns.db and ns.db.hud and ns.db.hud.goldGoal) or 0
        self:SetText(cur > 0 and tostring(cur) or "")
        if self.ClearFocus then self:ClearFocus() end
    end)
    eb:SetScript("OnEnter", function(self)
        if not (self.HasFocus and self:HasFocus()) then
            ebBorder:SetColor(C.text3, 0.95)
        end
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.GOLD_GOAL_LABEL, C.gold)
        tip:AddLine(L.TIP_GOAL_INPUT, C.text2[1], C.text2[2], C.text2[3], true)
        tip:Show()
    end)
    eb:SetScript("OnLeave", function(self)
        if not (self.HasFocus and self:HasFocus()) then
            ebBorder:SetColor(C.edge2, 0.95)
        end
        hideTip()
    end)
    p.goalInput = eb
    p.goalHint = ebHint
    p.syncGoalHint = syncHint

    function p:Refresh(clockOnly, nowArg)
        local now = nowArg or ns.Now()
        local fillMax = slotW - 2

        if clockOnly and sc.valid
            and not (confirmNewUntil > 0 and now >= confirmNewUntil)
            and not (confirmBest and now >= confirmBestUntil) then
            local running, elapsed, gph, netGph, gross, net, hasData, ahEst, autoPause = ns.Tracker.GetLiveRates(now)
            local slots, lockCount, _, nextIn, denied = ns.Lockouts.GetSlots(now)
            if running == sc.running and autoPause == sc.autoPause
                and gross == sc.gross and net == sc.net and ahEst == sc.ahEst
                and lockCount == sc.lockCount and #slots == sc.lockLen and denied == sc.denied then
                if hasData ~= sc.hasData then
                    sc.hasData = hasData
                    if now >= confirmNewUntil then
                        p.newBtn:SetSoftDisabled(not hasData)
                    end
                end
                local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
                local shownGph = useNet and netGph or gph
                if shownGph ~= sc.shownGph then
                    sc.shownGph = shownGph
                    local gphStr = ns.FormatGPH(shownGph)
                    if gphStr ~= sc.gphStr then
                        sc.gphStr = gphStr
                        p.kpis[1].val:SetText(gphStr)
                    end
                    local gphCol = (shownGph ~= 0) and UI.MoneyColor(shownGph, true) or C.textDim
                    if gphCol ~= sc.gphCol then
                        sc.gphCol = gphCol
                        p.kpis[1].val:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
                    end
                end
                if elapsed ~= sc.elapsed then
                    sc.elapsed = elapsed
                    p.kpis[4].val:SetText(ns.FormatDuration(elapsed, true))
                    syncGoalEta(useNet and net or gross, shownGph)
                end
                if #slots > 0 then
                    local offset = math.max(0, #slots - CAP)
                    local count = math.min(CAP, #slots)
                    for i = 1, count do
                        local r = p.slotRows[i]
                        local s = slots[offset + i]
                        if s then
                            local left, inside = ns.Lockouts.TimeLeft(s, now)
                            if not inside then
                                if left ~= r._lastLeft then
                                    r._lastLeft = left
                                    r.timer:SetText(ns.FormatDuration(left))
                                end
                                local fw = math.floor(fillMax * math.max(0, math.min(1, left / ns.LOCKOUT_WINDOW)) + 0.5)
                                if fw ~= r._lastFw then
                                    r._lastFw = fw
                                    if fw > 0 then
                                        r.fill:SetWidth(fw)
                                        r.fill:Show()
                                    else
                                        r.fill:Hide()
                                    end
                                end
                            end
                        end
                    end
                end
                local nextSec = (lockCount >= CAP and ns.PlainNum(nextIn)) and math.floor(nextIn + 0.5) or nil
                if nextSec ~= sc.lockNextSec then
                    sc.lockNextSec = nextSec
                    p.lockCount:SetText(ns.Lockouts.StartText(lockCount, nextIn))
                end
                local canR = ns.Lockouts.CanReset(false, lockCount, nextIn)
                if canR ~= sc.canReset then
                    sc.canReset = canR
                    p.resetBtn:SetSoftDisabled(not canR)
                    p.resetBtn:SetAction(canR and "reset" or "lock", L.RESET_BTN)
                end
                return
            end
        end

        local stats = ns.Tracker.GetStats(now)
        local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
        local shownGph = useNet and stats.netGph or stats.gph
        local gg = (ns.db and ns.db.hud and ns.db.hud.goldGoal) or 0

        -- KPI 1: GPH + rate/goal subline (currency-graded color: gold >= 1g, silver < 1g, copper < 1s)
        local gphStr = ns.FormatGPH(shownGph)
        p.kpis[1].val:SetText(gphStr)
        p.kpis[1].unit:SetText(L.GPH_SUFFIX .. (stats.ahEstCopper > 0 and "*" or ""))
        local gphCol = (shownGph ~= 0) and UI.MoneyColor(shownGph, true) or C.textDim
        p.kpis[1].val:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        if gg > 0 then
            local goalCopper = gg * 10000
            local earned = useNet and stats.net or stats.gross
            local pct = math.min(999, math.floor(math.max(0, earned) * 100 / goalCopper + 0.5))
            local goalStr = ns.FormatGPH(goalCopper):gsub("g$", "")
            p.kpis[1].sub:SetText(L.KPI_GOAL_SUB:format(goalStr, pct))
            local gc = pct >= 100 and C.okText or C.text3
            p.kpis[1].sub:SetTextColor(gc[1], gc[2], gc[3], 1)
            local fillW = math.floor((RIGHT_W - 2) * math.min(1, math.max(0, earned) / goalCopper) + 0.5)
            if fillW > 0 then
                p.goalFill:SetWidth(fillW)
                UI.SetColor(p.goalFill, pct >= 100 and C.ok or C.gold, 0.90)
                p.goalFill:Show()
            else
                p.goalFill:Hide()
            end
        else
            p.kpis[1].sub:SetText(useNet and L.KPI_NET_RATE or L.KPI_GROSS_RATE)
            p.kpis[1].sub:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            p.goalFill:Hide()
        end
        syncGoalEta(useNet and stats.net or stats.gross, shownGph)

        local costs = stats.deductedCosts
        p.kpis[2].lbl:SetText(costs > 0 and L.KPI_NET or L.KPI_SESSION)
        p.kpis[2].val:SetText(ns.FormatGold(stats.net, true))
        local amountCol = stats.net ~= 0 and UI.MoneyColor(stats.net, false) or C.textDim
        p.kpis[2].val:SetTextColor(amountCol[1], amountCol[2], amountCol[3], 1)
        if costs > 0 then
            p.kpis[2].sub:SetText(L.KPI_COSTS_SUB:format(ns.FormatGold(costs, true)))
        else
            p.kpis[2].sub:SetText(L.STATS_SORT_SAFE .. " " .. ns.FormatGold(stats.confirmed, true))
        end

        p.kpis[3].val:SetText(ns.FormatGold(stats.receivedCopper, true))
        if stats.pendingCount > 0 then
            p.kpis[3].sub:SetText(L.PRICE_PENDING .. " · " .. stats.pendingCount)
        else
            local mark = stats.ahEstCopper > 0 and "*" or ""
            p.kpis[3].sub:SetText(L.GOLD_UNSOLD_SHORT:format(ns.FormatGold(stats.unsoldCopper, true)) .. mark)
        end
        local subCol = stats.pendingCount > 0 and C.amber or stats.ahEstCopper > 0 and C.goldCoin or C.text3
        p.kpis[3].sub:SetTextColor(subCol[1], subCol[2], subCol[3], 1)

        -- KPI 4: Active time + status dot
        p.kpis[4].val:SetText(ns.FormatDuration(stats.elapsed, true))
        local isPaused = (not stats.running) and (stats.hasData or stats.autoPauseReason ~= nil)
        if stats.running then
            UI.SetColor(p.kpis[4].dot, C.ok, 1)
            p.kpis[4].sub:SetText(L.STATUS_ACTIVE)
            p.kpis[4].sub:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
        elseif isPaused then
            UI.SetColor(p.kpis[4].dot, C.amber, 1)
            local pTxt = (stats.autoPauseReason == "afk" and L.PAUSED_AFK)
                or (stats.autoPauseReason == "resting" and L.PAUSED_CITY) or L.PAUSED
            p.kpis[4].sub:SetText(pTxt)
            p.kpis[4].sub:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        else
            UI.SetColor(p.kpis[4].dot, C.textDim, 1)
            p.kpis[4].sub:SetText(L.READY)
            p.kpis[4].sub:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
        end

        local slots, lockCount, _, nextIn, denied = ns.Lockouts.GetSlots(now)
        p.lockHead:SetText(("%s  %d/%d"):format(L.LOCKOUTS_LABEL, lockCount, CAP))
        p.lockCount:SetText(ns.Lockouts.StartText(lockCount, nextIn))
        local lc = (lockCount >= CAP and C.emberRim) or (lockCount >= CAP - 1 and C.amber) or C.text2
        p.lockCount:SetTextColor(lc[1], lc[2], lc[3], 1)

        p.visitsEmpty:SetShown(#slots == 0)
        if #slots == 0 then
            p.visitsEmpty:SetText(denied and L.TIP_LOCKOUT_SERVER or L.VISITS_EMPTY)
            for i = 1, CAP do
                p.slotRows[i]:Hide()
            end
        else
            for i = 1, CAP do
                local r = p.slotRows[i]
                local s = slots[math.max(0, #slots - CAP) + i]
                local showRow = i <= #slots + 1
                r:SetShown(showRow)
                if showRow and s then
                    local left, inside = ns.Lockouts.TimeLeft(s, now)
                    local pct = math.max(0, math.min(1, left / ns.LOCKOUT_WINDOW))
                    local barCol = lockCount >= CAP and C.ember or C.gold
                    UI.SetColor(r.bg, C.stone, 0.65)
                    UI.SetColor(r.bar, barCol, 1)
                    local fw = math.floor(fillMax * pct + 0.5)
                    r._lastLeft, r._lastFw = left, fw
                    if fw > 0 then
                        r.fill:SetWidth(fw)
                        UI.SetColor(r.fill, barCol, 0.08)
                        r.fill:Show()
                    else
                        r.fill:Hide()
                    end
                    r.name:SetText(s.name or "Instance")
                    r.name:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
                    r.timer:SetText(inside and L.VISIT_ACTIVE or ns.FormatDuration(left))
                    r.timer:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
                elseif showRow then
                    r._lastLeft, r._lastFw = nil, nil
                    UI.SetColor(r.bg, C.stone, 0.25)
                    r.fill:Hide()
                    UI.SetColor(r.bar, C.edge, 0.45)
                    r.name:SetText(denied and L.SLOT_UNKNOWN or L.OPEN_SLOT)
                    r.name:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                    r.timer:SetText(denied and "--:--" or "")
                    r.timer:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                end
            end
        end

        local canR = ns.Lockouts.CanReset(false, lockCount, nextIn)
        p.resetBtn:SetSoftDisabled(not canR)
        p.resetBtn:SetAction(canR and "reset" or "lock", L.RESET_BTN)

        sc.valid = true
        sc.running, sc.hasData, sc.autoPause = stats.running, stats.hasData, stats.autoPauseReason
        sc.elapsed, sc.gross, sc.net, sc.ahEst = stats.elapsed, stats.gross, stats.net, stats.ahEstCopper
        sc.shownGph, sc.gphStr, sc.gphCol = shownGph, gphStr, gphCol
        sc.lockCount, sc.lockLen, sc.denied, sc.canReset = lockCount, #slots, denied, canR
        sc.lockNextSec = (lockCount >= CAP and ns.PlainNum(nextIn)) and math.floor(nextIn + 0.5) or nil

        if p.goalInput and not (p.goalInput.HasFocus and p.goalInput:HasFocus()) then
            p.goalInput:SetText(gg > 0 and tostring(gg) or "")
        end
        if p.syncGoalHint then p.syncGoalHint() end

        if confirmSession ~= ns.db.session or now >= confirmNewUntil then confirmSession, confirmNewUntil = nil, 0 end
        if stats.running then
            p.playBtn:SetAction("pause", L.BTN_PAUSE)
            p.playBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.gold, C.text, C.gold, 0.70)
        else
            p.playBtn:SetAction("play", isPaused and L.BTN_RESUME or L.BTN_START)
            p.playBtn:SetPalette(C.okBg, PLAY_HOVER_WIN, C.ok, C.okText, C.white, C.okText, 0.75)
        end
        if now < confirmNewUntil then
            p.newBtn:SetSoftDisabled(false)
            p.newBtn:SetAction("clear", L.BTN_CONFIRM)
            p.newBtn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            p.newBtn:SetAction("clear", L.BTN_NEW_SHORT)
            p.newBtn:SetPalette(C.stone2, C.stone3, C.edge, C.edge2, C.text2, C.text3, 0.70)
            p.newBtn:SetSoftDisabled(not stats.hasData)
        end

        local deQ = ns.Disenchant.GetQueue()
        local inC = type(InCombatLockdown) == "function" and InCombatLockdown()
        local showDE = frame and frame:IsShown() and activeTab == "session" and (#deQ > 0) and not inC
        p.deSlot:SetShown(showDE)
        local wBtn = showDE and ensureWinDeBtn() or winDeBtn
        if wBtn then
            if showDE then
                ns.Disenchant.SyncSecureOverlay(wBtn, p.deSlot, true, "DIALOG", L.DE_SHORT_NAME, ("%d×"):format(#deQ), C.text2)
            else
                ns.Disenchant.HideSecureOverlay(wBtn)
            end
        end

        if not clockOnly or sc.sortedCount == nil then
            local items = ns.Tracker.GetSortedItems()
            sc.sortedCount = #items
            local empty = (#items == 0)
            p.lootEmptyIco:SetShown(empty)
            p.lootEmpty:SetShown(empty)
            if empty then p.lootEmpty:SetText(stats.running and L.LOOT_WAIT or (isPaused and L.LOOT_PAUSED or L.NO_LOOT_YET)) end
            local maxLootOff = math.max(0, #items - LOOT_ROWS)
            if lootOffset > maxLootOff then lootOffset = maxLootOff end
            if lootOffset < 0 then lootOffset = 0 end
            lootFoot:SetShown(#items > 0)
            if #items == 0 then
                p.lootCount:SetText("")
            elseif #items > LOOT_ROWS then
                local firstI = lootOffset + 1
                local lastI = math.min(#items, lootOffset + LOOT_ROWS)
                p.lootCount:SetText((L.LOOT_RANGE_FMT or "%d–%d / %d"):format(firstI, lastI, #items))
            elseif #items == 1 then
                p.lootCount:SetText(L.LOOT_ENTRY)
            else
                p.lootCount:SetText(L.LOOT_ENTRIES:format(#items))
            end

            for i = 1, #p.lootRows do
                local r = p.lootRows[i]
                local it = items[lootOffset + i]
                local hover = _G.GameTooltip and _G.GameTooltip:IsOwned(r)
                r._entry = it
                if it then
                    r:Show()
                    ns.Media.SetTex(r.icon, it.icon or 134400)
                    local q = it.quality or 1
                    if q >= 2 then
                        local rr, rg, rb = UI.QualityColor(q)
                        r.icon.keyline:SetColorTexture(rr, rg, rb, 0.65)
                    else
                        r.icon.keyline:SetColorTexture(0, 0, 0, 0.90)
                    end

                    local hasQty = (it.count and it.count > 1)
                    r.qty:SetText(hasQty and (it.count .. "×") or "")
                    r.qty:SetShown(hasQty)
                    r.name:ClearAllPoints()
                    r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
                    r.name:SetPoint("RIGHT", hasQty and r.qty or r.srcBadge, "LEFT", -5, 0)
                    local name = it.name or "?"
                    if r._name ~= name or r._hasQty ~= hasQty then
                        r._name, r._hasQty = name, hasQty
                        r.name:SetText(name)
                        ns.Media.SetFont(r.name, 13, "body")
                        -- Two lines for long names, with room for quantity, source and value.
                        local available = LEFT_W - 34 - 5 - 64 - 6 - 72 - 6 - (hasQty and 42 or 0)
                        if r.name.GetUnboundedStringWidth and r.name:GetUnboundedStringWidth() > available then
                            ns.Media.SetFont(r.name, 12, "body")
                        end
                    end
                    local qr, qg, qb = UI.QualityTextColor(q)
                    r.name:SetTextColor(qr, qg, qb, 1)

                    local entryRule = ns.Prices.GetEntryRule(it)
                    local isPermVnd = entryRule ~= nil and entryRule.mode == "vendor" and entryRule.sell
                    local rawSrc = it.source or "VND"
                    local isDeSrc = (type(rawSrc) == "string" and rawSrc:find("%-DE$")) and true or false
                    local ahChip = L.SRC_CHIP_AH or "AH"
                    local deChip = L.SRC_CHIP_DE or "DE"
                    local vndChip = L.SRC_CHIP_VND or "Vendor"
                    -- Unified frameless flat-chip grammar for ALL sources (plain player-facing labels, full addon in tooltip)
                    r.srcBorder:SetColor(C.edge, 0)
                    r._isRuneProxy = false
                    local isIgnored = entryRule and entryRule.mode == "custom" and (entryRule.copper or 0) == 0
                    if it.pendingQualityCheck then
                        r._badgeTxt, r._tipSrc, r._badgeCol = "…", L.PRICE_PENDING, C.amber
                        UI.SetColor(r.srcBg, C.stone2, 0.45)
                        r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                    elseif it.soldCount == it.count and it.count > 0 then
                        r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_SOLD, vndChip, C.okText
                        UI.SetColor(r.srcBg, C.okBg, 0.95)
                        r.src:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
                    elseif entryRule and entryRule.mode == "custom" then
                        if isIgnored then
                            r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_IGNORED, L.RULE_MODE_IGNORE, C.textDim
                            UI.SetColor(r.srcBg, C.stone2, 0.45)
                            r.src:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                        else
                            r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_CUSTOM, L.RULE_MODE_CUSTOM, C.sky
                            UI.SetColor(r.srcBg, C.skyBg, 0.95)
                            r.src:SetTextColor(C.sky[1], C.sky[2], C.sky[3], 1)
                        end
                    elseif isPermVnd then
                        r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_RULE, L.LOOT_RULE_PRICE, C.amber
                        UI.SetColor(r.srcBg, C.amberBg, 0.95)
                        r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                    elseif entryRule and entryRule.mode == "vendor" then
                        r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, L.RULE_MODE_VENDOR, C.gold
                        UI.SetColor(r.srcBg, C.stone2, 0.92)
                        r.srcBorder:SetColor(C.gold, 0.65)
                        r.src:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
                    elseif entryRule and entryRule.mode == "market" then
                        if rawSrc == "VND" then
                            r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. "?", L.RULE_MARKET_MISSING, C.amber
                            UI.SetColor(r.srcBg, C.amberBg, 0.95)
                            r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                        else
                            local srcTip = L.RULE_MODE_MARKET .. " · " .. (fullSrcMap[rawSrc] or ahChip) .. (it.stale and "!" or "")
                            r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. (it.stale and "!" or ""), srcTip, it.stale and C.amber or C.sky
                            UI.SetColor(r.srcBg, it.stale and C.amberBg or C.skyBg, 0.95)
                            r.src:SetTextColor(r._badgeCol[1], r._badgeCol[2], r._badgeCol[3], 1)
                        end
                    elseif isDeSrc then
                        local deBase = isDeSrc and rawSrc:match("^(.-)%-DE$") or nil
                        local deTip = (deBase and fullSrcMap[deBase]) and (L.DE_BTN_NAME .. " · " .. fullSrcMap[deBase]) or L.DE_BTN_NAME
                        r._badgeTxt, r._tipSrc, r._badgeCol = deChip, deTip, C.arcane
                        UI.SetColor(r.srcBg, C.arcaneBg, 0.95)
                        r.src:SetTextColor(C.arcane[1], C.arcane[2], C.arcane[3], 1)
                    elseif it.forcedVendor then
                        r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, L.TIP_VENDOR_FIXED, C.gold
                        UI.SetColor(r.srcBg, C.stone2, 0.92)
                        r.srcBorder:SetColor(C.gold, 0.65)
                        r.src:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
                    elseif it.stale then
                        local isRuneProxy = it.id == ns.Prices.DEMONIC_RUNE_ID and rawSrc ~= "VND"
                        r._isRuneProxy = isRuneProxy
                        local srcTip = (fullSrcMap[rawSrc] or ahChip) .. "!"
                        if isRuneProxy then srcTip = L.DARK_RUNE_NAME .. " · " .. srcTip end
                        r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. "!", srcTip, C.amber
                        UI.SetColor(r.srcBg, C.amberBg, 0.95)
                        r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                    elseif rawSrc == "VND" then
                        r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, vndChip, C.text3
                        UI.SetColor(r.srcBg, C.stone2, 0.45)
                        r.src:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                    else
                        local isRuneProxy = it.id == ns.Prices.DEMONIC_RUNE_ID
                        r._isRuneProxy = isRuneProxy
                        local srcTip = fullSrcMap[rawSrc] or ahChip
                        if isRuneProxy then srcTip = L.DARK_RUNE_NAME .. " · " .. srcTip end
                        r._badgeTxt, r._tipSrc, r._badgeCol = ahChip, srcTip, C.text2
                        UI.SetColor(r.srcBg, C.stone2, 0.92)
                        r.src:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
                    end
                    r.src:SetText(r._badgeTxt)

                    local totalV = it.totalValue or 0
                    local vc = isIgnored and C.textDim or UI.MoneyColor(totalV, false)
                    r.val:SetText(it.pendingQualityCheck and "–" or ns.FormatGold(totalV, true))
                    r.val:SetTextColor(vc[1], vc[2], vc[3], 1)
                    if hover then r:ShowLootTip() end
                else
                    if hover then hideTip(); lootHints() end
                    r:Hide()
                end
            end
        end

        if runsMode == "recent" then
            local hist = ns.Tracker.GetRunHistory()
            sc.runsCount = #hist
            local maxOff = math.max(0, #hist - #p.pbRows)
            if recentOffset > maxOff then recentOffset = maxOff end
            if recentOffset < 0 then recentOffset = 0 end
            p.pbEmpty:SetText(L.NO_RECENT_RUNS)
            p.pbEmpty:SetShown(#hist == 0)
            for i = 1, #p.pbRows do
                local r = p.pbRows[i]
                local rec = hist[recentOffset + i]
                r._key = nil
                r._best = nil
                r._recent = rec
                if rec then
                    r:Show()
                    if ns.Media.SetZone(r.bossIco, rec.name, rec.key) then
                        r.bossKey:Show()
                        r.bossIco:Show()
                        r.vecIco:Hide()
                    else
                        r.bossKey:Hide()
                        r.bossIco:Hide()
                        r.vecIco:Show()
                    end
                    r.del:Hide()
                    UI.SetColor(r.hl, C.stone2, 0)
                    r.gold:Show()
                    local title = shortRunNames[rec.name] or rec.name or "Instance"
                    if r._title ~= title then
                        r._title = title
                        r.name:SetText(title)
                        ns.Media.SetFont(r.name, 13, "body")
                        if r.name.GetUnboundedStringWidth and r.name:GetUnboundedStringWidth() > 127 then
                            ns.Media.SetFont(r.name, 12, "body")
                        end
                    end
                    r.best:ClearAllPoints()
                    r.best:SetPoint("RIGHT", r.gold, "LEFT", -6, 0)
                    r.best:SetText(ns.FormatDuration(rec.duration))
                    local tc = rec.isNewPB and C.okText or C.text
                    r.best:SetTextColor(tc[1], tc[2], tc[3], 1)
                    local cop = rec.copper or 0
                    if cop > 0 or rec.measured then
                        local gc = UI.MoneyColor(cop, false)
                        r.gold:SetText(ns.RunReview.Amount(rec))
                        r.gold:SetTextColor(gc[1], gc[2], gc[3], 1)
                    elseif rec.isNewPB then
                        r.gold:SetText(L.SHARE_PB_TAG or "PB")
                        r.gold:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
                    elseif ns.PlainNum(rec.delta) and rec.delta ~= 0 then
                        local dc = rec.delta < 0 and C.okText or C.amber
                        r.gold:SetText(ns.FormatDelta(rec.delta))
                        r.gold:SetTextColor(dc[1], dc[2], dc[3], 1)
                    else
                        r.gold:SetText("--")
                        r.gold:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                    end
                else
                    r:Hide()
                end
            end
        else
            local runs = ns.Tracker.GetBestRuns()
            sc.runsCount = #runs
            recentOffset = math.min(recentOffset, math.max(0, #runs - #p.pbRows))
            p.pbEmpty:SetText(L.NO_RUNS_YET)
            p.pbEmpty:SetShown(#runs == 0)
            for i = 1, #p.pbRows do
                local r = p.pbRows[i]
                local rec = runs[recentOffset + i]
                r._key = rec and rec.key or nil
                r._best = rec
                r._recent = nil
                if rec then
                    r:Show()
                    if ns.Media.SetZone(r.bossIco, rec.name, rec.key) then
                        r.bossKey:Show()
                        r.bossIco:Show()
                        r.vecIco:Hide()
                    else
                        r.bossKey:Hide()
                        r.bossIco:Hide()
                        r.vecIco:Show()
                    end
                    r.gold:Hide()
                    r.del:Show()
                    local armed = confirmBest == rec and now < confirmBestUntil
                    UI.SetColor(r.hl, C.emberBg, armed and 0.65 or 0)
                    r.del:SetPalette(C.stone2, 0, C.edge, C.emberRim, armed and C.emberRim or C.edge2, C.emberRim, 0)
                    if r._title then ns.Media.SetFont(r.name, 13, "body") end
                    r._title = nil
                    r.name:SetText(rec.name or "Instance")
                    r.best:ClearAllPoints()
                    r.best:SetPoint("RIGHT", -24, 0)
                    r.best:SetText(armed and L.BTN_CONFIRM or ns.FormatDuration(rec.bestSec))
                    local col = armed and C.emberRim or C.gold
                    r.best:SetTextColor(col[1], col[2], col[3], 1)
                else
                    r:Hide()
                end
            end
        end
        if p.runsSeg and p.runsSeg.Sync then p.runsSeg:Sync() end
    end
    return p
end

local function buildStatsTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local view = "all" -- "all" | "inst" | "log" (finished sessions)
    -- Sessions run from new to old and compare by rate. Keep the order picked
    -- for the spots so it is still there on the way back.
    local sortBy, spotSort = "total", "total"
    local confirmClearUntil = 0
    local confirmSpotKey = nil
    local confirmSpotUntil = 0
    local statsOffset = 0
    local stc = {}
    p:SetScript("OnHide", function() confirmSpotKey, confirmClearUntil, confirmSpotUntil = nil, 0, 0 end)

    -- 4 KPI cards matching Session tab strip; AH est* calm white (no amber/gold clash)
    p.kpis = {}
    local kpiDefs = {
        { L.STATS_TOTAL,     C.gold },
        { L.STATS_CONFIRMED, C.okText },
        { L.STATS_AH_EST,    C.text },
        { L.STATS_TIME,      C.text },
    }
    for i = 1, 4 do
        local box = kpiCard(p, i, kpiDefs[i][1], kpiDefs[i][2])
        if i == 4 then
            ns.Media.SetFont(box.sub, 13, "num")
            box.sub:SetTextColor(C.goldCoin[1], C.goldCoin[2], C.goldCoin[3], 1)
        end
        p.kpis[i] = box
    end

    -- Spot comparison section (648x318, mouse-wheel scrollable when > 7 spots)
    local zBox = sectionCard(p, CONTENT_W, LOWER_H, L.STATS_BY_ZONE, "chart", C.gold)
    zBox:SetPoint("TOPLEFT", PAD, ROW_Y)
    zBox.head:SetWidth(148)
    zBox:EnableMouse(true)
    if zBox.EnableMouseWheel then zBox:EnableMouseWheel(true) end
    zBox:SetScript("OnMouseWheel", function(_, delta)
        local nZones = (stc.snap and stc.snap.zones and #stc.snap.zones)
            or 0
        local maxOff = math.max(0, nZones - #p.rows)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, statsOffset + step))
        if nextOff ~= statsOffset then
            statsOffset = nextOff
            p:Refresh()
        end
    end)

    p.clearBtn = UI.ActionButton(zBox, 92, 24, "clear", L.STATS_RESET, "stone", function()
        local now = ns.Now()
        local hasData
        if view == "log" then
            hasData = #ns.db.sessionLog > 0
        else
            local st = ns.Tracker.GetLifetimeStats(now, false, "total")
            hasData = (#(st.zones or {}) > 0) or ((st.total or 0) > 0) or ((st.elapsed or 0) > 0)
        end
        if not hasData and now >= confirmClearUntil then return end
        if now >= confirmClearUntil then
            confirmClearUntil = now + 4
            p:Refresh()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
            return
        end
        confirmClearUntil = 0
        if view == "log" then
            ns.RunReview.ClearSessions()
            ns.Print(L.SESSIONS_CLEARED)
        else
            ns.Tracker.ResetLifetime()
            ns.Print(L.MSG_STATS_CLEARED)
        end
    end)
    p.clearBtn:SetPoint("TOPRIGHT", 0, -6)

    -- A pending confirmation belongs to the list it was given for.
    function p.SetView(v)
        statsOffset, confirmClearUntil, confirmSpotKey = 0, 0, nil
        view = v
        sortBy = v == "log" and "gph" or spotSort
        p.filterSeg:Sync()
        p:Refresh()
    end
    p.filterSeg = UI.Segmented(zBox, 228, 24, {
        { value = "all",  label = L.STATS_ALL },
        { value = "inst", label = L.STATS_INST_ONLY },
        { value = "log",  label = L.STATS_SESSIONS },
    }, function() return view end, p.SetView, "stone")
    p.filterSeg:SetPoint("RIGHT", p.clearBtn, "LEFT", -8, 0)

    p.sortSeg = UI.Segmented(zBox, 202, 24, {
        { value = "total",   label = L.STATS_SORT_TOTAL },
        { value = "gph",     label = L.STATS_SORT_GPH },
        { value = "safeGph", label = L.STATS_SORT_SAFE },
    }, function() return sortBy end, function(v)
        statsOffset = 0
        sortBy, spotSort = v, v
        p:Refresh()
    end, "stone")
    p.sortSeg:SetPoint("RIGHT", p.filterSeg, "LEFT", -8, 0)

    -- The heading supplies the unit so the numbers leave room for long spot names.
    local BAR_W, ROW_W = 114, CONTENT_W
    local function heading(label, offset)
        local fs = UI.Text(zBox, 13, C.text3, "strong")
        if offset < 0 then fs:SetPoint("RIGHT", zBox, "TOPRIGHT", offset, -48)
        else fs:SetPoint("LEFT", zBox, "TOPLEFT", offset, -48) end
        fs:SetText(label)
        return fs
    end
    local colSplit = heading(L.STATS_COL_SPLIT, 270)
    local colTotal = heading(L.STATS_COL_TOTAL, -26)
    p.colHeads = {
        heading(L.STATS_COL_SPOT, 6), heading(L.STATS_COL_RUNS, 229), colSplit,
        heading(L.STATS_COL_TYPICAL, -225), heading(L.STATS_COL_RATE, -126), colTotal,
    }

    p.empty = UI.Hint(zBox, 14, C.text2)
    p.empty:SetPoint("CENTER", 0, -4)
    p.empty:SetText(L.STATS_EMPTY)

    p.rows = {}
    for i = 1, 7 do
        local r = CreateFrame("Button", nil, zBox)
        r:SetSize(ROW_W, 34)
        r:SetPoint("TOPLEFT", 0, -60 - (i - 1) * 36)
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.stone, (i % 2 == 1) and 0.45 or 0)
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone3, 0)

        -- 24x24 boss / open-world icon badge (separate non-TRILINEAR vs vector textures)
        r.badge = CreateFrame("Frame", nil, r)
        r.badge:SetSize(26, 26)
        r.badge:SetPoint("LEFT", 6, 0)
        r.badgeBg = r.badge:CreateTexture(nil, "BACKGROUND")
        r.badgeBg:SetAllPoints(r.badge)
        UI.SetColor(r.badgeBg, C.void, 0.95)
        r.badgeBorder = UI.Border(r.badge, C.edge2, 0.90)

        r.zoneIco = UI.Unsnap(r.badge:CreateTexture(nil, "ARTWORK"))
        r.zoneIco:SetSize(24, 24)
        r.zoneIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.zoneIco:SetPoint("CENTER", 0, 0)
        r.zoneIco:Hide()

        r.vecIco = UI.Unsnap(r.badge:CreateTexture(nil, "ARTWORK"))
        r.vecIco:SetSize(14, 14)
        r.vecIco:SetPoint("CENTER", 0, 0)
        r.ico = r.vecIco

        r.name = UI.Text(r, 14, C.text, "strong")
        r.name:SetPoint("LEFT", r.badge, "RIGHT", 9, 0)
        r.name:SetWidth(180)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(true)
        if r.name.SetMaxLines then r.name:SetMaxLines(2) end

        r.when = UI.Text(r, 12, C.text3, "num")
        r.when:SetPoint("BOTTOMLEFT", r.badge, "BOTTOMRIGHT", 9, -2)
        r.when:SetWidth(180)
        r.when:SetJustifyH("LEFT")
        r.when:SetWordWrap(false)

        r.meta = UI.Text(r, 12, C.text3, "body")
        r.meta:SetPoint("LEFT", r, "LEFT", 225, 0)
        r.meta:SetWidth(40)
        r.meta:SetJustifyH("CENTER")

        -- Borderless two-tone stacked bar: Emerald (Safe) + Gold (AH/DE*)
        r.bar = CreateFrame("Frame", nil, r)
        r.bar:SetSize(BAR_W, 6)
        r.bar:SetPoint("LEFT", r, "LEFT", 270, 0)
        local barBg = r.bar:CreateTexture(nil, "BACKGROUND")
        barBg:SetAllPoints(r.bar)
        UI.SetColor(barBg, C.void, 0.78)
        r.fillSafe = r.bar:CreateTexture(nil, "ARTWORK")
        r.fillSafe:SetPoint("TOPLEFT", 0, 0)
        r.fillSafe:SetHeight(6)
        UI.SetColor(r.fillSafe, C.ok, 0.95)
        r.fillAH = r.bar:CreateTexture(nil, "ARTWORK")
        r.fillAH:SetHeight(6)
        UI.SetColor(r.fillAH, C.gold, 0.95)

        r.typical = UI.Text(r, 13, C.text2, "num")
        r.typical:SetPoint("RIGHT", -225, 0)
        r.typical:SetWidth(102)
        r.typical:SetJustifyH("RIGHT")
        r.typical:SetWordWrap(false)

        r.gph = UI.Text(r, 13, C.text2, "num")
        r.gph:SetPoint("RIGHT", -126, 0)
        r.gph:SetWidth(90)
        r.gph:SetJustifyH("RIGHT")

        r.val = UI.Text(r, 13, C.gold, "num")
        r.val:SetPoint("RIGHT", -26, 0)
        r.val:SetWidth(92)
        r.val:SetJustifyH("RIGHT")

        -- A spot is identified by its key, a finished session by its record.
        local function rowID()
            return r._zone and (r._zone.log or r._zone.key)
        end
        local function isArmed()
            local id = rowID()
            return id ~= nil and confirmSpotKey == id and ns.Now() < confirmSpotUntil
        end
        local function requestRemoveSpot()
            local id, now = rowID(), ns.Now()
            if not id then return end
            if isArmed() then
                confirmSpotKey = nil
                confirmSpotUntil = 0
                hideTip()
                if r._zone.log then
                    ns.RunReview.RemoveSession(id)
                else
                    ns.Tracker.RemoveLifetimeZone(id)
                end
                return
            end
            confirmSpotKey = id
            confirmSpotUntil = now + 4
            p:Refresh()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
        end

        r.del = UI.IconButton(r, 18, "close", C.edge2, C.emberRim, requestRemoveSpot, true)
        r.del:SetPoint("RIGHT", -4, 0)
        -- Seven crosses compete with the numbers. Show the one under the pointer.
        function r:ShowDelete(hover)
            self.del:SetAlpha((hover or isArmed()) and 1 or 0)
        end
        r:ShowDelete(false)
        r.del:HookScript("OnEnter", function(self)
            r:ShowDelete(true)
            UI.SetColor(r.hl, C.stone3, 0.72)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            local isConf = isArmed()
            local what = r._zone and r._zone.log and L.SESSIONS_REMOVE or L.TIP_CLEAR_SPOT
            UI.TipHeader(tip, isConf and L.BTN_CONFIRM or what, isConf and C.emberRim or C.text)
            if isConf then
                tip:AddLine(L.TIP_CLEAR_SPOT_CONFIRM, C.text2[1], C.text2[2], C.text2[3], true)
            end
            tip:Show()
        end)
        r.del:HookScript("OnLeave", function()
            local isConf = isArmed()
            r:ShowDelete(false)
            UI.SetColor(r.hl, isConf and C.emberBg or C.stone3, isConf and 0.65 or 0)
            hideTip()
        end)

        r:SetScript("OnClick", function(self, btn)
            if btn == "RightButton" then
                requestRemoveSpot()
            elseif self._zone and self._zone.log and type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                ns.Tracker.ShareSummary(nil, "log", self._zone.log)
            end
        end)

        local function showSessionTip(self, z, tip)
            local rec = z.log
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            local zTex = ns.Media.ZoneIcon(z.name, z.key)
            UI.TipHeader(tip, z.name, C.gold, ns.RunReview.When(rec.at), C.text3, zTex, zTex ~= nil)
            UI.TipRow(tip, L.STATS_CONFIRMED, ns.FormatGold(z.confirmed, true), C.text2, C.okText)
            if z.ahEstCopper > 0 then
                UI.TipRow(tip, L.STATS_TIP_AH_LBL, ns.FormatGold(z.ahEstCopper, true), C.text2, C.amber)
            end
            if z.costs > 0 then
                UI.TipRow(tip, L.NET_VALUE, L.KPI_COSTS_SUB:format(ns.FormatGold(z.costs, true)), C.text2, C.amber)
            end
            if (rec.pending or 0) > 0 then
                UI.TipRow(tip, L.PRICE_PENDING, tostring(rec.pending), C.text2, C.amber)
            end
            UI.TipSpacer(tip)
            UI.TipRow(tip, L.KPI_TIME, ns.FormatDuration(rec.elapsed, true), C.text2, C.text)
            if rec.spots and #rec.spots > 1 then
                for _, spot in ipairs(rec.spots) do
                    UI.TipRow(tip, spot.name, ns.FormatDuration(spot.sec, true), C.text3, C.text2)
                end
            end
            if rec.char then UI.TipRow(tip, L.RUN_TIP_CHAR, rec.char, C.text2, C.text2) end
            UI.TipSpacer(tip)
            tip:AddLine(L.SESSIONS_PRICES, C.text3[1], C.text3[2], C.text3[3], true)
            local chan = ns.Tracker.ShareChannelLabel(ns.Tracker.ResolveShareChannel(nil))
            UI.TipHint(tip, L.TIP_KEY_SHIFT, ("%s (%s)"):format(L.SESSIONS_SHARE, chan))
            UI.TipHint(tip, L.TIP_KEY_RCLICK, L.SESSIONS_REMOVE)
            tip:Show()
        end

        r:SetScript("OnEnter", function(self)
            self:ShowDelete(true)
            UI.SetColor(self.hl, C.stone3, 0.72)
            local z = self._zone
            local tip = _G.GameTooltip
            if tip and z and z.log then
                showSessionTip(self, z, tip)
            elseif tip and z then
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                local tag = z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD
                local zTex = ns.Media.ZoneIcon(z.name, z.key)
                UI.TipHeader(tip, z.name, C.gold, tag, z.isInstance and C.goldCoin or C.sky, zTex, zTex ~= nil)
                UI.TipRow(tip, L.STATS_TIP_RAW_LBL, ns.FormatGold(z.rawCopper, true), C.text2, C.okText)
                UI.TipRow(tip, L.STATS_TIP_VENDOR_LBL, ns.FormatGold(z.vendorCopper, true), C.text2, C.okText)
                if (z.ahEstCopper or 0) > 0 then
                    UI.TipRow(tip, L.STATS_TIP_AH_LBL, ns.FormatGold(z.ahEstCopper, true), C.text2, C.amber)
                end
                if (z.elapsed or 0) > 0 then
                    UI.TipSpacer(tip)
                    UI.TipRow(tip, L.STATS_TIP_TIME_LBL, ns.FormatDuration(z.elapsed, true), C.text2, C.text)
                    UI.TipRow(tip, L.STATS_TIP_SAFE_GPH_LBL,
                        ns.FormatGPH(z.safeGph or 0) .. L.GPH_UNIT_SHORT, C.text2, C.okText)
                    local star = (z.ahEstCopper or 0) > 0 and "*" or ""
                    UI.TipRow(tip, L.STATS_TIP_TOTAL_GPH_LBL .. star,
                        ns.FormatGPH(z.gph or 0) .. L.GPH_UNIT_SHORT, C.text2, UI.MoneyColor(z.gph or 0, true))
                end
                if self._sharePct then
                    UI.TipRow(tip, L.STATS_TIP_SHARE_LBL, ("%d%%"):format(self._sharePct), C.text2, C.text)
                end
                if (z.runs or 0) > 0 then
                    UI.TipSpacer(tip)
                    if z.isInstance and z.avgPerRun and z.measuredRuns > 0 then
                        local avgTime = z.avgRunSec and ns.FormatDuration(z.avgRunSec) or "--:--"
                        UI.TipRow(tip, L.STATS_TIP_RUNS_LBL,
                            ("%d · Ø %s · Ø %s"):format(z.measuredRuns, ns.FormatGold(z.avgPerRun or 0, true), avgTime),
                            C.text2, C.text)
                        ns.RunReview.AddTypical(tip, z.key:match("^inst:(.*)$"), true)
                        if z.capGph then
                            UI.TipRow(tip, L.STATS_TIP_CAP5_LBL,
                                ns.FormatGPH(z.capGph) .. L.GPH_UNIT_SHORT, C.text2, C.sky)
                        end
                    else
                        UI.TipRow(tip, L.STATS_TIP_RUNS_LBL,
                            z.runs == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(z.runs), C.text2, C.text)
                    end
                end
                if z.isInstance then
                    tip:AddLine(L.TIP_TYPICAL, C.text3[1], C.text3[2], C.text3[3], true)
                end
                UI.TipSpacer(tip)
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_REMOVE_SPOT)
                tip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self)
            self:ShowDelete(false)
            UI.SetColor(self.hl, C.stone3, 0)
            hideTip()
        end)
        p.rows[i] = r
    end

    -- Honest legend + asterisk footnote at bottom of section (vertically centered in 28px strip)
    local footDiv = zBox:CreateTexture(nil, "ARTWORK")
    footDiv:SetPoint("BOTTOMLEFT", 0, 28)
    footDiv:SetPoint("BOTTOMRIGHT", 0, 28)
    footDiv:SetHeight(1)
    UI.SetColor(footDiv, C.edge, 0.55)

    local dotSafe = zBox:CreateTexture(nil, "ARTWORK")
    dotSafe:SetSize(8, 8)
    dotSafe:SetPoint("BOTTOMLEFT", 2, 10)
    UI.SetColor(dotSafe, C.ok, 1)
    local lblSafe = UI.Text(zBox, 12, C.text2, "body")
    lblSafe:SetPoint("LEFT", dotSafe, "RIGHT", 6, 0)
    lblSafe:SetText(L.STATS_LEGEND_SAFE)

    local dotAH = zBox:CreateTexture(nil, "ARTWORK")
    dotAH:SetSize(8, 8)
    dotAH:SetPoint("LEFT", lblSafe, "RIGHT", 14, 0)
    UI.SetColor(dotAH, C.gold, 1)
    local lblAH = UI.Text(zBox, 12, C.text2, "body")
    lblAH:SetPoint("LEFT", dotAH, "RIGHT", 6, 0)
    lblAH:SetText(L.STATS_LEGEND_AH)

    local footnote = UI.Hint(zBox, 12)
    p.footnote = footnote
    footnote:SetPoint("RIGHT", zBox, "BOTTOMRIGHT", -2, 14)
    footnote:SetJustifyH("RIGHT")
    footnote:SetText(L.STATS_TYPICAL_NOTE)

    local function updateRowBars(r, z, maxMetric)
        local safeMetric, ahMetric
        if sortBy == "gph" then
            safeMetric = z.safeGph or 0
            ahMetric = math.max(0, (z.gph or 0) - safeMetric)
        elseif sortBy == "safeGph" then
            safeMetric = z.safeGph or 0
            ahMetric = 0
        else
            safeMetric = z.confirmed or 0
            ahMetric = z.ahEstCopper or 0
        end
        local safeW = math.floor(BAR_W * (safeMetric / maxMetric) + 0.5)
        local ahW = math.floor(BAR_W * (ahMetric / maxMetric) + 0.5)
        if safeW > BAR_W then safeW = BAR_W end
        if safeW + ahW > BAR_W then ahW = math.max(0, BAR_W - safeW) end
        if safeW ~= r._lastSafeW then
            r._lastSafeW = safeW
            if safeW > 0 then
                r.fillSafe:Show()
                r.fillSafe:SetWidth(safeW)
            else
                r.fillSafe:Hide()
            end
        end
        if ahW ~= r._lastAhW or (ahW > 0 and safeW ~= r._lastAhOff) then
            r._lastAhW = ahW
            r._lastAhOff = safeW
            if ahW > 0 then
                r.fillAH:Show()
                r.fillAH:ClearAllPoints()
                r.fillAH:SetPoint("TOPLEFT", r.bar, "TOPLEFT", safeW, 0)
                r.fillAH:SetWidth(ahW)
            else
                r.fillAH:Hide()
            end
        end
    end

    local function tickStats(now)
        if not stc.valid or not stc.snap then return false end
        if (confirmClearUntil > 0 and now >= confirmClearUntil)
            or (confirmSpotKey and now >= confirmSpotUntil) then
            return false
        end
        local s = ns.db and ns.db.session
        local running = (type(s) == "table" and s.running == true)
        local activeKey = (running and s.activeZoneKey) or nil
        if running ~= stc.running or activeKey ~= stc.activeKey
            or (s and (s.rawCopper ~= stc.rawCopper or s.itemCopper ~= stc.itemCopper
                or s.repairCopper ~= stc.repairCopper or s.consumableCopper ~= stc.consumableCopper)) then
            return false
        end
        if not running then return true end

        local dt = math.max(0, now - stc.snapAt)
        local st = stc.snap
        local elapsed = stc.baseElapsed + dt
        if elapsed == stc.lastElapsed then return true end
        if stc.lastElapsed == 0 then return false end -- The reset button becomes available.
        stc.lastElapsed = elapsed

        p.kpis[4].val:SetText(ns.FormatDuration(elapsed, true))
        local avgGph = (elapsed >= 1) and math.floor((st.total or 0) * 3600 / math.max(60, elapsed) + 0.5) or 0
        if avgGph ~= stc.lastAvgGph then
            stc.lastAvgGph = avgGph
            local avgStr = avgGph ~= 0 and L.STATS_AVG_GPH:format(ns.FormatGPH(avgGph)) or ""
            if avgStr ~= stc.lastAvgGphStr then
                stc.lastAvgGphStr = avgStr
                p.kpis[4].sub:SetText(avgStr)
            end
            local avgCol = (avgGph ~= 0) and UI.MoneyColor(avgGph, false) or C.text3
            if avgCol ~= stc.lastAvgCol then
                stc.lastAvgCol = avgCol
                p.kpis[4].sub:SetTextColor(avgCol[1], avgCol[2], avgCol[3], 1)
            end
        end

        local idx = stc.activeIdx
        local zones = st.zones
        local az = idx and zones[idx]
        if az then
            local zEl = (az._baseElapsed or 0) + dt
            local firstSecond = az.elapsed == 0
            az.elapsed = zEl
            local denom = zEl >= 60 and zEl or 60
            az.gph = (az.total > 0 and zEl >= 1) and math.floor(az.total * 3600 / denom + 0.5) or 0
            az.safeGph = (az.confirmed > 0 and zEl >= 1) and math.floor(az.confirmed * 3600 / denom + 0.5) or 0
            if sortBy ~= "total" and ns.Tracker.ZoneMoved(zones, idx, sortBy) then return false end
            local rowIdx = idx - statsOffset
            if rowIdx >= 1 and rowIdx <= #p.rows then
                local r = p.rows[rowIdx]
                local shownGph = (sortBy == "safeGph") and (az.safeGph or 0) or (az.gph or 0)
                if firstSecond or shownGph ~= r._lastShownGph then
                    r._lastShownGph = shownGph
                    local gStr = zEl > 0 and (ns.FormatGPH(shownGph) .. L.GPH_UNIT_SHORT) or "--"
                    if gStr ~= r._lastGphStr then
                        r._lastGphStr = gStr
                        r.gph:SetText(gStr)
                    end
                    local gCol = (sortBy == "safeGph") and C.okText
                        or (shownGph > 0 and UI.MoneyColor(shownGph, sortBy == "gph") or C.text3)
                    if gCol ~= r._lastGphCol then
                        r._lastGphCol = gCol
                        r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                    end
                end
            end
            if sortBy == "gph" or sortBy == "safeGph" then
                local topMetric = zones[1] and (zones[1][sortBy] or 0) or 0
                local maxMetric = (topMetric > 0) and topMetric or 1
                if idx == 1 then
                    for i = 1, #p.rows do
                        local r = p.rows[i]
                        if r._zone then updateRowBars(r, r._zone, maxMetric) end
                    end
                elseif rowIdx >= 1 and rowIdx <= #p.rows then
                    updateRowBars(p.rows[rowIdx], az, maxMetric)
                end
            end
        end
        return true
    end

    function p:Refresh(clockOnly, nowArg)
        local now = nowArg or ns.Now()
        if clockOnly and tickStats(now) then return end
        if confirmClearUntil > 0 and now >= confirmClearUntil then
            confirmClearUntil = 0
        end
        if confirmSpotKey and now >= confirmSpotUntil then
            confirmSpotKey = nil
            confirmSpotUntil = 0
        end

        local isLog = view == "log"
        local st = ns.Tracker.GetLifetimeStats(now, view == "inst", sortBy)
        local spotCount = #st.zones
        if isLog then st.zones = ns.RunReview.SessionRows() end
        local zones = st.zones
        local hasAny = #zones > 0 or not isLog and ((st.total or 0) > 0 or (st.elapsed or 0) > 0)

        if now < confirmClearUntil then
            p.clearBtn:SetSoftDisabled(false)
            p.clearBtn:SetAction("clear", L.STATS_RESET_CONFIRM)
            p.clearBtn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            p.clearBtn:SetAction("clear", L.STATS_RESET)
            p.clearBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.text3, C.text2, C.text3, 0.70)
            p.clearBtn:SetSoftDisabled(not hasAny)
        end

        -- Keep KPI precision aligned so Safe + AH/DE always adds up cleanly to Total
        local wholeStats = math.abs(st.total or 0) >= 10000000
        local dispTotal = st.total or 0
        local dispSafe = st.confirmed or 0
        local dispAH = st.ahEstCopper or 0
        if wholeStats and (st.costs or 0) == 0 then
            local totG = math.floor(math.abs(dispTotal) / 10000 + 0.5)
            local safeG = math.floor(math.abs(dispSafe) / 10000 + 0.5)
            local ahG = math.max(0, totG - safeG)
            dispTotal = (dispTotal < 0 and -1 or 1) * totG * 10000
            dispSafe = (dispSafe < 0 and -1 or 1) * safeG * 10000
            dispAH = ahG * 10000
        end

        p.kpis[1].val:SetText(formatStatsMoney(dispTotal, wholeStats))
        p.kpis[1].lbl:SetText(st.costs > 0 and L.KPI_NET or L.STATS_TOTAL)
        local totCol = (st.total ~= 0) and UI.MoneyColor(st.total, true) or C.textDim
        p.kpis[1].val:SetTextColor(totCol[1], totCol[2], totCol[3], 1)
        local spotSub = (spotCount == 0 and "") or (spotCount == 1 and L.STATS_SPOT_ONE or L.STATS_SPOTS_FMT:format(spotCount))
        if (st.costs or 0) > 0 then
            local costStr = L.STATS_COSTS_NOTE:format(ns.FormatGold(st.costs, true))
            spotSub = costStr
        end
        p.kpis[1].sub:SetText(st.pendingCount > 0 and (L.PRICE_PENDING .. " · " .. st.pendingCount) or spotSub)

        p.kpis[2].val:SetText(formatStatsMoney(dispSafe, wholeStats))
        local safePct = (st.gross > 0) and math.floor(st.confirmed * 100 / st.gross + 0.5) or 0
        p.kpis[2].sub:SetText(st.gross > 0 and L.STATS_SHARE_SUB:format(safePct) or "")

        p.kpis[3].val:SetText(formatStatsMoney(dispAH, wholeStats))
        local ahCol = (st.ahEstCopper > 0) and UI.MoneyColor(st.ahEstCopper, false) or C.textDim
        p.kpis[3].val:SetTextColor(ahCol[1], ahCol[2], ahCol[3], 1)
        local ahPct = 100 - safePct
        p.kpis[3].sub:SetText(st.gross > 0 and L.STATS_SHARE_SUB:format(ahPct) or "")

        p.kpis[4].val:SetText(ns.FormatDuration(st.elapsed, true))
        local avgStr = st.avgGph ~= 0 and L.STATS_AVG_GPH:format(ns.FormatGPH(st.avgGph)) or ""
        p.kpis[4].sub:SetText(avgStr)
        local avgCol = (st.avgGph ~= 0) and UI.MoneyColor(st.avgGph, false) or C.text3
        p.kpis[4].sub:SetTextColor(avgCol[1], avgCol[2], avgCol[3], 1)

        p.empty:SetShown(#zones == 0)
        p.empty:SetText(isLog and L.SESSIONS_EMPTY or L.STATS_EMPTY)
        for i = 1, #p.colHeads do p.colHeads[i]:SetShown(#zones > 0) end
        zBox.head:SetText(isLog and L.SESSIONS_HEAD or L.STATS_BY_ZONE)
        p.colHeads[1]:SetText(isLog and L.SESSION_LABEL or L.STATS_COL_SPOT)
        p.colHeads[4]:SetText(isLog and L.GOLD_RECEIVED or L.STATS_COL_TYPICAL)
        p.sortSeg:SetShown(not isLog)

        local safeOnly = sortBy == "safeGph"
        colTotal:SetText(safeOnly and L.STATS_SORT_SAFE or L.STATS_COL_TOTAL)
        colSplit:SetText(safeOnly and L.STATS_CONFIRMED or L.STATS_COL_SPLIT)
        local topMetric = zones[1] and (zones[1][sortBy] or 0) or 0
        if isLog then
            local best
            for i = 1, #zones do
                -- Half a minute with one lucky drop is not a record.
                if zones[i].elapsed >= 600 and (not best or zones[i].gph > best.gph) then best = zones[i] end
                topMetric = math.max(topMetric, zones[i].gph, zones[i].safeGph)
            end
            footnote:SetText(best and best.gph > 0 and #zones > 1
                and L.SESSIONS_BEST:format(ns.FormatGPH(best.gph) .. L.GPH_UNIT_SHORT, best.name) or "")
        else
            footnote:SetText(L.STATS_TYPICAL_NOTE)
        end
        local maxMetric = (topMetric > 0) and topMetric or 1
        local sumZone = 0
        for i = 1, #zones do sumZone = sumZone + (safeOnly and zones[i].confirmed or zones[i].total) end

        local maxStatsOff = math.max(0, #zones - #p.rows)
        if statsOffset > maxStatsOff then statsOffset = maxStatsOff end
        if statsOffset < 0 then statsOffset = 0 end

        local sess = ns.db and ns.db.session
        local running = (type(sess) == "table" and sess.running == true)
        local activeKey = (running and sess.activeZoneKey) or nil
        local activeIdx = nil
        if activeKey and not isLog then
            for i = 1, #zones do
                if zones[i].key == activeKey then
                    activeIdx = i
                    zones[i]._baseElapsed = zones[i].elapsed or 0
                    break
                end
            end
        end

        for i = 1, #p.rows do
            local r = p.rows[i]
            local z = zones[statsOffset + i]
            r._zone = z
            if z then
                r:Show()
                if ns.Media.SetZone(r.zoneIco, z.name, z.key) then
                    r.zoneIco:SetVertexColor(1, 1, 1, 1)
                    r.zoneIco:Show()
                    r.vecIco:Hide()
                    r.ico = r.zoneIco
                    r.badgeBorder:SetColor(z.isInstance and C.itemEdge or C.edge2, 0.95)
                elseif z.isInstance then
                    ns.Media.SetTex(r.vecIco, ns.Media.Icon("dungeon"))
                    r.vecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
                    r.vecIco:Show()
                    r.zoneIco:Hide()
                    r.ico = r.vecIco
                    r.badgeBorder:SetColor(C.itemEdge, 0.95)
                else
                    ns.Media.SetTex(r.vecIco, ns.Media.Icon("world"))
                    r.vecIco:SetVertexColor(C.sky[1], C.sky[2], C.sky[3], 0.90)
                    r.vecIco:Show()
                    r.zoneIco:Hide()
                    r.ico = r.vecIco
                    r.badgeBorder:SetColor(C.edge2, 0.90)
                end
                r.name:ClearAllPoints()
                if isLog then
                    r.name:SetPoint("TOPLEFT", r.badge, "TOPRIGHT", 9, 2)
                    r.when:SetText(ns.RunReview.When(z.log.at) .. " · " .. ns.FormatMinutes(math.floor(z.elapsed / 60 + 0.5)))
                else
                    r.name:SetPoint("LEFT", r.badge, "RIGHT", 9, 0)
                end
                r.when:SetShown(isLog)
                r.name:SetWordWrap(not isLog)
                r.name:SetText(z.name or "?")
                if (z.runs or 0) > 0 then
                    r.meta:SetText(tostring(z.runs))
                else
                    r.meta:SetText(z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD)
                end

                r._lastSafeW, r._lastAhW, r._lastAhOff = nil, nil, nil
                updateRowBars(r, z, maxMetric)

                local sample = not isLog and z.isInstance and ns.RunReview.Typical(z.key:match("^inst:(.*)$"))
                local typical, sampleCol = "–", C.textDim
                if sample and sample.typical then
                    local val = safeOnly and sample.confirmed or sample.typical
                    typical = ns.FormatGold(val, true) .. (val > sample.confirmed and "*" or "")
                    sampleCol = safeOnly and C.okText or C.text
                elseif sample then
                    typical = L.RUN_SAMPLE:format(sample.n)
                    sampleCol = C.text3
                end
                if isLog then
                    typical, sampleCol = ns.FormatGold(z.log.received or 0, true), C.okText
                end
                r.typical:SetText(typical)
                r.typical:SetTextColor(sampleCol[1], sampleCol[2], sampleCol[3], 1)
                local total = safeOnly and z.confirmed or z.total
                local share = (sumZone > 0) and math.floor(total * 100 / sumZone + 0.5) or 0
                r._sharePct = share
                local shownGph = (sortBy == "safeGph") and (z.safeGph or 0) or (z.gph or 0)
                local gStr = z.elapsed > 0 and (ns.FormatGPH(shownGph) .. L.GPH_UNIT_SHORT) or "--"
                r.gph:SetText(gStr)
                local gCol = (sortBy == "safeGph") and C.okText
                    or (shownGph > 0 and UI.MoneyColor(shownGph, sortBy == "gph") or C.text3)
                r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                r._lastShownGph, r._lastGphStr, r._lastGphCol = shownGph, gStr, gCol
                local vCol = safeOnly and C.okText or (total > 0 and UI.MoneyColor(total, sortBy == "total") or C.text3)
                r.val:SetTextColor(vCol[1], vCol[2], vCol[3], 1)
                r.val:SetText(ns.FormatGold(total, true))
                local isSpotConf = (confirmSpotKey == (z.log or z.key)) and (now < confirmSpotUntil)
                r:ShowDelete((r.IsMouseOver and r:IsMouseOver()) or false)
                UI.SetColor(r.hl, isSpotConf and C.emberBg or C.stone3, isSpotConf and 0.65 or 0)
                r.del:SetPalette(C.stone2, 0, C.edge, C.emberRim, isSpotConf and C.emberRim or C.edge2, C.emberRim, 0)
            else
                r._lastShownGph, r._lastGphStr, r._lastGphCol = nil, nil, nil
                r:Hide()
            end
        end
        stc.valid = true
        stc.snap = st
        stc.snapAt = now
        stc.baseElapsed = st.elapsed
        stc.lastElapsed = st.elapsed
        stc.lastAvgGph = st.avgGph
        stc.lastAvgGphStr = avgStr
        stc.lastAvgCol = avgCol
        stc.running = running
        stc.activeKey = activeKey
        stc.activeIdx = activeIdx
        stc.rawCopper = sess and sess.rawCopper
        stc.itemCopper = sess and sess.itemCopper
        stc.repairCopper = sess and sess.repairCopper
        stc.consumableCopper = sess and sess.consumableCopper
        p.sortSeg:Sync()
        p.filterSeg:Sync()
    end
    return p
end

local function buildPricesTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local sView = CreateFrame("Frame", nil, p)
    sView:SetAllPoints(p)
    p.settingsView = sView
    local viewMode = "settings"

    p.rulesView = ns.ItemRules and ns.ItemRules.BuildManager and ns.ItemRules.BuildManager(p, WIN_W, WIN_H - 74, function()
        p.SetView("settings")
    end) or nil

    function p.SetView(mode)
        viewMode = (mode == "rules" and p.rulesView) and "rules" or "settings"
        sView:SetShown(viewMode == "settings")
        if p.rulesView then p.rulesView:SetShown(viewMode == "rules") end
        p:Refresh()
    end

    addCenterDivider(sView)

    local LX, LW = SET_LX, SET_LW
    local RX, RW = SET_RX, SET_RW

    groupHeading(sView, LX, -14, L.SEC_PRICE_ORDER, "coins", C.gold)

    local hint = UI.Hint(sView, 13, C.text2)
    hint:SetPoint("TOPLEFT", LX, -37)
    hint:SetWidth(LW)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.PRICE_HINT)

    local NUM_SRC = 8
    local ROW_TOP, ROW_H, ROW_STEP = 76, 37, 39
    local dragFrom, dragTarget = nil, nil

    local dropLine = sView:CreateTexture(nil, "OVERLAY")
    dropLine:SetSize(LW, 2)
    UI.SetColor(dropLine, C.gold, 1)
    dropLine:Hide()

    local dragGhost = CreateFrame("Frame", nil, sView)
    dragGhost:SetSize(LW, ROW_H)
    if dragGhost.SetFrameLevel and p.GetFrameLevel then
        dragGhost:SetFrameLevel((p:GetFrameLevel() or 10) + 20)
    end
    UI.Slab(dragGhost, C.stone2, 0.96, C.gold)
    dragGhost.rank = UI.Text(dragGhost, 13, C.gold, "num")
    dragGhost.rank:SetPoint("LEFT", 20, 0)
    dragGhost.dot = dragGhost:CreateTexture(nil, "ARTWORK")
    dragGhost.dot:SetSize(7, 7)
    dragGhost.dot:SetPoint("LEFT", 36, 0)
    dragGhost.name = UI.Text(dragGhost, 13, C.white, "strong")
    dragGhost.name:SetPoint("TOPLEFT", 50, -4)
    dragGhost.status = UI.Text(dragGhost, 12, C.text2, "body")
    dragGhost.status:SetPoint("TOPLEFT", 50, -20)
    dragGhost:Hide()

    local function updateDragPreview(cursorY)
        if not dragFrom then return end
        local topY = (p.GetTop and p:GetTop()) or nil
        local relY
        if ns.PlainNum(cursorY) and ns.PlainNum(topY) and topY > 0 then
            relY = (topY - ROW_TOP) - cursorY
        else
            relY = (dragFrom - 1) * ROW_STEP + ROW_H / 2
        end
        local clampedY = math.max(0, math.min((NUM_SRC - 1) * ROW_STEP, relY - ROW_H / 2))
        dragGhost:ClearAllPoints()
        dragGhost:SetPoint("TOPLEFT", sView, "TOPLEFT", LX, -(ROW_TOP + math.floor(clampedY + 0.5)))

        local target = math.max(1, math.min(NUM_SRC, math.floor(relY / ROW_STEP) + 1))
        dragTarget = target
        if target ~= dragFrom then
            local lineY = (target < dragFrom)
                and (ROW_TOP + (target - 1) * ROW_STEP - 2)
                or (ROW_TOP + (target - 1) * ROW_STEP + ROW_H + 1)
            dropLine:ClearAllPoints()
            dropLine:SetPoint("TOPLEFT", sView, "TOPLEFT", LX, -lineY)
            dropLine:Show()
        else
            dropLine:Hide()
        end
    end

    local function cancelDrag()
        if not dragFrom then return end
        local prev = p.srcRows[dragFrom]
        dragFrom, dragTarget = nil, nil
        p:SetScript("OnUpdate", nil)
        dragGhost:Hide()
        dropLine:Hide()
        if prev then p:Refresh() end
    end

    local function finishDrag()
        if not dragFrom then return end
        local fromIdx, toIdx = dragFrom, dragTarget or dragFrom
        dragFrom, dragTarget = nil, nil
        p:SetScript("OnUpdate", nil)
        dragGhost:Hide()
        dropLine:Hide()
        if fromIdx ~= toIdx then
            ns.Prices.MovePriorityTo(fromIdx, toIdx)
        end
        p:Refresh()
    end

    local function startDrag(idx)
        local r = p.srcRows[idx]
        if not r or not r._key then return end
        dragFrom = idx
        dragTarget = idx
        dragGhost.rank:SetText(tostring(idx))
        dragGhost.name:SetText(r.name:GetText() or "")
        dragGhost.status:SetText(r.status:GetText() or "")
        if r._key == "vendor" then
            UI.SetColor(dragGhost.dot, C.gold, 1)
        else
            UI.SetColor(dragGhost.dot, ns.Prices.IsAvailable(r._key) and C.ok or C.edge2, 1)
        end
        r:SetAlpha(0.35)
        dragGhost:Show()
        local function tick()
            if not dragFrom then return end
            local mouseDownFn = _G.IsMouseButtonDown
            if type(mouseDownFn) == "function" and not mouseDownFn("LeftButton") then
                finishDrag()
                return
            end
            local cy
            if type(GetCursorPosition) == "function" then
                local _, rawY = GetCursorPosition()
                local scale = (p.GetEffectiveScale and p:GetEffectiveScale()) or 1
                if not ns.PlainNum(scale) or scale <= 0 then scale = 1 end
                if ns.PlainNum(rawY) then cy = rawY / scale end
            end
            updateDragPreview(cy)
        end
        tick()
        p:SetScript("OnUpdate", tick)
    end

    p:HookScript("OnHide", cancelDrag)
    p._updateDragPreview = updateDragPreview

    p.srcRows = {}
    for i = 1, NUM_SRC do
        local r = CreateFrame("Frame", nil, sView)
        r:SetSize(LW, ROW_H)
        r:SetPoint("TOPLEFT", LX, -ROW_TOP - (i - 1) * ROW_STEP)
        -- Flat obsidian list rows separated by 1px hairlines (zero stacked inner boxes)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.stone, 0)
        if i < NUM_SRC then
            r.sep = r:CreateTexture(nil, "ARTWORK")
            r.sep:SetPoint("BOTTOMLEFT", 0, -1)
            r.sep:SetPoint("BOTTOMRIGHT", 0, -1)
            r.sep:SetHeight(1)
            UI.SetColor(r.sep, C.edge, 0.42)
        end
        r:EnableMouse(true)
        r:RegisterForDrag("LeftButton")

        r.accentBar = r:CreateTexture(nil, "ARTWORK")
        r.accentBar:SetPoint("TOPLEFT", 0, 0)
        r.accentBar:SetPoint("BOTTOMLEFT", 0, 0)
        r.accentBar:SetWidth(2)
        r.accentBar:Hide()

        -- Subtle 6-dot drag grip on the left edge
        r.gripDots = {}
        for col = 0, 1 do
            for row = 0, 2 do
                local d = r:CreateTexture(nil, "ARTWORK")
                d:SetSize(2, 2)
                d:SetPoint("LEFT", r, "LEFT", 8 + col * 4, (1 - row) * 4)
                UI.SetColor(d, C.edge2, 0.90)
                r.gripDots[#r.gripDots + 1] = d
            end
        end

        r.rank = UI.Text(r, 13, C.text3, "num")
        r.rank:SetPoint("LEFT", 20, 0)
        r.dot = r:CreateTexture(nil, "ARTWORK")
        r.dot:SetSize(7, 7)
        r.dot:SetPoint("LEFT", 35, 0)

        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("TOPLEFT", 49, -4)
        r.name:SetWidth(170)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.status = UI.Text(r, 12, C.text3, "body")
        r.status:SetPoint("TOPLEFT", 49, -20)

        -- Box-free inline PRIMARY label right next to status (symmetric spacing around middot, zero nested box/chip)
        r.primaryFs = UI.Text(r, 12, C.okText, "caps")
        r.primaryFs:SetPoint("LEFT", r.status, "RIGHT", 0, 0)
        r.primaryFs:SetText(" · " .. ns.Upper(L.PRIMARY_BADGE))
        r.primaryFs:Hide()

        local function setGripHover(on)
            local col = on and C.text2 or C.edge2
            for g = 1, #r.gripDots do
                UI.SetColor(r.gripDots[g], col, on and 1 or 0.90)
            end
            if not dragFrom then
                if on then
                    UI.SetColor(r.bg, r._isPrimary and r._primaryBgCol or C.stone2, r._isPrimary and 0.52 or 0.55)
                else
                    UI.SetColor(r.bg, r._isPrimary and r._primaryBgCol or C.stone, r._isPrimary and r._primaryBgAlpha or 0)
                end
            end
        end
        r:SetScript("OnEnter", function() setGripHover(true) end)
        r:SetScript("OnLeave", function() setGripHover(false) end)
        r:SetScript("OnDragStart", function() startDrag(i) end)
        r:SetScript("OnDragStop", finishDrag)

        r.downBtn = UI.IconButton(r, 22, "chevron-down", C.text2, C.white, function()
            ns.Prices.MovePriority(i, 1)
            p:Refresh()
        end, true)
        r.downBtn:SetPoint("RIGHT", -5, 0)

        r.upBtn = UI.IconButton(r, 22, "chevron-up", C.text2, C.white, function()
            ns.Prices.MovePriority(i, -1)
            p:Refresh()
        end, true)
        r.upBtn:SetPoint("RIGHT", r.downBtn, "LEFT", -2, 0)

        -- Shared UI.Switch primitive (zero copy-paste switches)
        local sw = UI.Switch(r,
            function()
                return r._key and (r._key == "vendor" or ns.db.prices.enabled[r._key] ~= false)
            end,
            function(v)
                if r._key and r._key ~= "vendor" then
                    ns.Prices.SetEnabled(r._key, v)
                    p:Refresh()
                end
            end)
        sw:SetPoint("RIGHT", r.upBtn, "LEFT", -8, 0)
        r.onBtn = sw

        p.srcRows[i] = r
    end

    -- Left footer: TSM price source, level with the quality filter on the right
    addGroupRule(sView, LX, -399, LW)
    local tsmLbl = UI.Text(sView, 13, C.text2, "strong")
    tsmLbl:SetPoint("TOPLEFT", LX, -412)
    tsmLbl:SetText(L.OPT_TSM_SOURCE)
    p.tsmLbl = tsmLbl

    p.tsmHint = UI.Hint(sView, 12)
    p.tsmHint:SetPoint("TOPRIGHT", sView, "TOPLEFT", LX + LW, -412)
    p.tsmHint:SetJustifyH("RIGHT")
    p.tsmHint:SetText(L.TSM_INACTIVE)

    local tsmOptions = {
        { value = "DBMinBuyout",     label = "MinBuyout",  tipKey = "TIP_TSM_MINBUYOUT" },
        { value = "DBMarket",        label = "DBMarket",   tipKey = "TIP_TSM_MARKET" },
        { value = "DBRegionSaleAvg", label = "RegionSale", tipKey = "TIP_TSM_REGION" },
        { value = "AHDBMinBuyout",   label = "AHDBMin",    tipKey = "TIP_TSM_AHDB" },
    }
    p.tsmSeg = UI.Segmented(sView, LW, 26, tsmOptions, function() return ns.db.prices.tsmSource end, function(v)
        ns.db.prices.tsmSource = v
        ns.Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
        p:Refresh()
    end, "stone")
    p.tsmSeg:SetPoint("TOPLEFT", LX, -431)
    for i, button in ipairs(p.tsmSeg.buttons) do
        local option = tsmOptions[i]
        button:HookScript("OnEnter", function(self)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, L.OPT_TSM_SOURCE, C.gold, option.value, C.text)
            tip:AddLine(L[option.tipKey], C.text2[1], C.text2[2], C.text2[3], true)
            local tsmActive = ns.Prices.IsAvailable("tsm") and (ns.db.prices.enabled.tsm ~= false)
            if tsmActive and not ns.Prices.IsTSMSourceValid(option.value) then
                UI.TipSpacer(tip)
                tip:AddLine(L.TIP_TSM_SOURCE_UNAVAILABLE, C.amber[1], C.amber[2], C.amber[3], true)
            end
            tip:Show()
        end)
        button:HookScript("OnLeave", hideTip)
    end

    -- Right column: Costs & Fees -> Hairline -> Valuation & Filter (unique C.gold section icons across all 4 tabs)
    groupHeading(sView, RX, -14, L.SEC_COSTS_FEES, "chart", C.gold)

    p.tAH = UI.Toggle(sView, RW, L.OPT_AH_CUT, L.OPT_AH_CUT_SUB,
        function() return ns.db.prices.deductAHCut end,
        function(v)
            ns.db.prices.deductAHCut = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end, 38)
    p.tAH:SetPoint("TOPLEFT", RX, -40)

    p.tRep = UI.Toggle(sView, RW, L.OPT_REPAIRS, L.OPT_REPAIRS_SUB,
        function() return ns.db.prices.deductRepairs end,
        function(v)
            ns.db.prices.deductRepairs = v
            ns.Emit("TRACKER_UPDATED")
        end, 38)
    p.tRep:SetPoint("TOPLEFT", RX, -84)

    p.tCons = UI.Toggle(sView, RW, L.OPT_CONSUMABLES, L.OPT_CONSUMABLES_SUB,
        function() return ns.db.prices.deductConsumables end,
        function(v)
            ns.db.prices.deductConsumables = v
            if v and ns.Tracker and ns.Tracker.SnapshotConsumables then
                ns.Tracker.SnapshotConsumables()
            end
            ns.Emit("TRACKER_UPDATED")
        end, 38)
    p.tCons:SetPoint("TOPLEFT", RX, -128)

    addGroupRule(sView, RX, -176, RW)

    groupHeading(sView, RX, -190, L.SEC_VALUATION_FILTER, "disenchant", C.gold)

    p.rulesBtn = UI.ActionButton(sView, 126, 22, "coins", L.RULES_BTN, "stone", function()
        p.SetView("rules")
    end)
    p.rulesBtn:SetPoint("TOPRIGHT", sView, "TOPLEFT", RX + RW, -186)
    p.rulesBtn:SetShown(p.rulesView ~= nil)

    p.tBoP = UI.Toggle(sView, RW, L.OPT_BOP_DE, L.OPT_BOP_DE_SUB,
        function() return ns.db.prices.bopUseDisenchant end,
        function(v)
            ns.db.prices.bopUseDisenchant = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end, 38)
    p.tBoP:SetPoint("TOPLEFT", RX, -216)

    p.tTrashBoE = UI.Toggle(sView, RW, L.OPT_TRASH_BOE, L.OPT_TRASH_BOE_SUB,
        function() return ns.db.prices.protectTrashBoE ~= false end,
        function(v)
            ns.db.prices.protectTrashBoE = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end, 38)
    p.tTrashBoE:SetPoint("TOPLEFT", RX, -260)

    p.tDemonicRune = UI.Toggle(sView, RW, L.OPT_DEMONIC_RUNE, L.OPT_DEMONIC_RUNE_SUB,
        function() return ns.db.prices.demonicRuneAsDarkRune == true end,
        function(v)
            ns.db.prices.demonicRuneAsDarkRune = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end, 38)
    p.tDemonicRune:SetPoint("TOPLEFT", RX, -304)

    local profitLbl = UI.Text(sView, 13, C.text2, "strong")
    profitLbl:SetPoint("TOPLEFT", RX, -355)
    profitLbl:SetText(L.OPT_MIN_PROFIT)

    local margins = {
        { value = 0,  label = "0%" },
        { value = 5,  label = "5%" },
        { value = 10, label = "10%" },
        { value = 20, label = "20%" },
        { value = 30, label = "30%" },
    }
    p.profitSeg = UI.Segmented(sView, RW, 24, margins, ns.Prices.GetMinProfitPct, function(v)
        ns.db.prices.deMinMarginPct = v
        ns.Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end, "stone")
    p.profitSeg:SetPoint("TOPLEFT", RX, -374)
    for i, button in ipairs(p.profitSeg.buttons) do
        local option = margins[i]
        button:HookScript("OnEnter", function(self)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, L.OPT_MIN_PROFIT, C.gold, option.label, C.text)
            tip:AddLine(L.OPT_MIN_PROFIT_TIP, C.text2[1], C.text2[2], C.text2[3], true)
            UI.TipSpacer(tip)
            local example = ns.db.prices.deductAHCut and L.OPT_MIN_PROFIT_CUT or L.OPT_MIN_PROFIT_NO_CUT
            local listing = ns.Prices.MinAuctionPrice(1000, option.value)
            tip:AddLine(example:format(ns.FormatGold(listing)), C.text[1], C.text[2], C.text[3], true)
            tip:Show()
        end)
        button:HookScript("OnLeave", hideTip)
    end

    local qLbl = UI.Text(sView, 13, C.text2, "strong")
    qLbl:SetPoint("TOPLEFT", RX, -412)
    qLbl:SetText(L.OPT_MIN_QUALITY)

    p.qSeg = UI.Segmented(sView, RW, 26, {
        { value = 0, label = L.QUALITY_0, dotColor = UI.QUALITY[0] },
        { value = 1, label = L.QUALITY_1, dotColor = UI.QUALITY[1] },
        { value = 2, label = L.QUALITY_2, dotColor = UI.QUALITY[2] },
        { value = 3, label = L.QUALITY_3, dotColor = UI.QUALITY[3] },
    }, function() return ns.db.prices.minQuality end, function(v)
        ns.db.prices.minQuality = v
    end, "stone")
    p.qSeg:SetPoint("TOPLEFT", RX, -431)

    function p:Refresh()
        if viewMode == "rules" and p.rulesView then
            p.rulesView:Refresh()
            return
        end
        local ruleCount = ns.Prices.CountItemRules()
        if ruleCount > 0 then
            p.rulesBtn:SetAction("coins", L.RULES_BTN_FMT:format(ruleCount))
            p.rulesBtn:SetPalette(C.stone2, C.stone3, C.gold, C.gold, C.gold, C.gold, 0.70)
        else
            p.rulesBtn:SetAction("coins", L.RULES_BTN)
            p.rulesBtn:SetPalette(C.stone2, C.stone3, C.edge, C.edge2, C.text2, C.text3, 0.70)
        end
        local prio = ns.db.prices.priority
        local primaryIdx = nil
        for i = 1, #prio do
            local key = prio[i]
            if ns.Prices.IsAvailable(key) and (key == "vendor" or ns.db.prices.enabled[key] ~= false) then
                primaryIdx = i
                break
            end
        end

        for i = 1, NUM_SRC do
            local r = p.srcRows[i]
            local key = prio[i]
            r._key = key
            r.upBtn:SetSoftDisabled(i == 1)
            r.downBtn:SetSoftDisabled(i == #prio)
            local avail = ns.Prices.IsAvailable(key)
            local on = (key == "vendor") or (ns.db.prices.enabled[key] ~= false)
            local isPrimary = (i == primaryIdx)

            r.rank:SetText(tostring(i))
            r.name:SetText(L[SOURCE_NAMES[key]] or key)

            if key == "vendor" then
                UI.SetColor(r.dot, C.gold, 1)
                r.status:SetText(L.STATUS_FALLBACK)
                r.status:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                r.onBtn:Hide()
            else
                UI.SetColor(r.dot, avail and C.ok or C.edge2, 1)
                r.status:SetText(avail and L.STATUS_READY or L.STATUS_MISSING)
                local sc = avail and C.okText or C.text3
                r.status:SetTextColor(sc[1], sc[2], sc[3], 1)
                r.onBtn:Show()
                r.onBtn:SetUnavailable(not avail)
                r.onBtn:Sync()
            end

            if isPrimary then
                local isVnd = (key == "vendor")
                local accCol = isVnd and C.gold or C.ok
                local txtCol = isVnd and C.gold or C.okText
                r._isPrimary = true
                r._primaryBgCol = C.stone
                r._primaryBgAlpha = 0.36
                UI.SetColor(r.bg, C.stone, 0.36)
                UI.SetColor(r.accentBar, accCol, 0.95)
                r.accentBar:Show()
                r.primaryFs:SetTextColor(txtCol[1], txtCol[2], txtCol[3], 1)
                r.primaryFs:Show()
                r.name:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
                r.rank:SetTextColor(accCol[1], accCol[2], accCol[3], 1)
                r:SetAlpha(1)
            else
                r._isPrimary = false
                r._primaryBgCol = nil
                r._primaryBgAlpha = nil
                UI.SetColor(r.bg, C.stone, 0)
                r.accentBar:Hide()
                r.primaryFs:Hide()
                r.rank:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                if not avail and key ~= "vendor" then
                    r.name:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
                    r:SetAlpha(0.83)
                elseif not on then
                    r.name:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                    r:SetAlpha(0.77)
                else
                    r.name:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
                    r:SetAlpha(1)
                end
            end
        end

        local tsmActive = ns.Prices.IsAvailable("tsm") and (ns.db.prices.enabled.tsm ~= false)
        local tsmSrcOk = (not tsmActive) or ns.Prices.IsTSMSourceValid(ns.db.prices.tsmSource)
        p.tsmSeg:SetSoftDisabled(not tsmActive)
        p.tsmSeg:Sync()
        if not tsmActive then
            p.tsmHint:SetText(L.TSM_INACTIVE)
            p.tsmHint:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            p.tsmHint:Show()
        elseif not tsmSrcOk then
            p.tsmHint:SetText(L.TSM_SOURCE_UNAVAILABLE)
            p.tsmHint:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
            p.tsmHint:Show()
        else
            p.tsmHint:Hide()
        end

        p.tAH:Sync()
        p.tRep:Sync()
        p.tCons:Sync()
        p.tBoP:Sync()
        p.tTrashBoE:Sync()
        p.tDemonicRune:Sync()
        p.profitSeg:Sync()
        p.qSeg:Sync()
    end
    return p
end

local function buildHudTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    addCenterDivider(p)

    local function changed() ns.Emit("HUD_CHANGED") end
    local LX, LW = SET_LX, SET_LW
    local RX, RW = SET_RX, SET_RW

    -- Left column: Appearance -> Hairline -> Behavior (unified icon + C.text2 caps headings)
    groupHeading(p, LX, -14, L.SEC_HUD_MODE, "expand", C.gold)

    -- Unified calm stone + 2px HIVE-Ember underline language across all segmented controls
    p.modeSeg = UI.Segmented(p, LW, 28, {
        { value = "compact", label = L.MODE_COMPACT },
        { value = "micro", label = L.MODE_MICRO },
    }, function() return ns.db.hud.mode end, function(v)
        ns.HUD.SetMode(v)
    end, "stone")
    p.modeSeg:SetPoint("TOPLEFT", LX, -72)
    p.tShow = UI.Toggle(p, LW, L.OPT_SHOW_HUD, nil,
        function() return ns.db.hud.shown end,
        function(v) ns.HUD.SetShown(v) end)
    p.tShow:SetPoint("TOPLEFT", LX, -38)

    p.scaleSl = UI.Slider(p, LW, L.OPT_SCALE, 0.70, 1.50, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.scale end,
        function(v) ns.db.hud.scale = v; changed() end, 1.0)
    p.scaleSl:SetPoint("TOPLEFT", LX, -114)

    p.alphaSl = UI.Slider(p, LW, L.OPT_OPACITY, 0.0, 1.0, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.bgAlpha end,
        function(v) ns.db.hud.bgAlpha = v; changed() end)
    p.alphaSl:SetPoint("TOPLEFT", LX, -162)

    p.tFrame = UI.Toggle(p, LW, L.OPT_FRAMELESS, nil,
        function() return ns.db.hud.frameless end,
        function(v) ns.db.hud.frameless = v; changed() end)
    p.tFrame:SetPoint("TOPLEFT", LX, -210)

    addGroupRule(p, LX, -243, LW)

    groupHeading(p, LX, -258, L.SEC_HUD_BEHAVIOR, "lock", C.gold)

    p.tLock = UI.Toggle(p, LW, L.OPT_LOCK_HUD, nil,
        function() return ns.db.hud.locked end,
        function(v) ns.db.hud.locked = v; changed() end)
    p.tLock:SetPoint("TOPLEFT", LX, -284)

    p.tClick = UI.Toggle(p, LW, L.OPT_COMBAT_CLICK, L.OPT_COMBAT_CLICK_SUB,
        function() return ns.db.hud.clickThroughCombat end,
        function(v) ns.db.hud.clickThroughCombat = v; changed() end)
    p.tClick:SetPoint("TOPLEFT", LX, -318)

    p.tAutoPause = UI.Toggle(p, LW, L.OPT_AUTO_PAUSE, nil,
        function() return ns.db.hud.autoPauseIdle end,
        function(v)
            ns.db.hud.autoPauseIdle = v
            if ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                ns.Tracker.CheckIdleAutoPause()
            end
            changed()
        end)
    p.tAutoPause:SetPoint("TOPLEFT", LX, -380)

    p.tMini = UI.Toggle(p, LW, L.OPT_MINIMAP, nil,
        function() return ns.db.minimap.show end,
        function(v)
            ns.db.minimap.show = v
            if ns.MinimapButton then ns.MinimapButton.Refresh() end
        end)
    p.tMini:SetPoint("TOPLEFT", LX, -416)

    -- Right column: Shown in HUD -> Hairline -> Instances & Alerts
    groupHeading(p, RX, -14, L.SEC_HUD_PARTS, "gear", C.gold)

    p.microHint = UI.Hint(p, 12, C.amber)
    p.microHint:SetPoint("TOPRIGHT", p, "TOPLEFT", RX + RW, -14)
    p.microHint:SetJustifyH("RIGHT")
    p.microHint:SetText(L.MICRO_MODE_ACTIVE)
    p.microHint:Hide()

    local parts = {
        { key = "showSessionTotal", label = L.PART_TOTAL },
        { key = "showSplit",        label = L.PART_SPLIT, tileOnly = true },
        { key = "showRunTimer",     label = L.PART_RUN },
        { key = "showResetBtn",     label = L.PART_RESET },
        { key = "showDisenchant",   label = L.PART_DE },
        { key = "showBagActions",   label = L.PART_BAG_ACTIONS },
        { key = "showLootTicker",   label = L.PART_LOOT,  tileOnly = true },
    }
    p.partToggles = {}
    p.partDefs = parts
    for i = 1, #parts do
        local def = parts[i]
        local t = UI.Toggle(p, RW, def.label, nil,
            function() return ns.db.hud[def.key] end,
            function(v) ns.db.hud[def.key] = v; changed() end)
        t:SetPoint("TOPLEFT", RX, -38 - (i - 1) * 32)
        p.partToggles[i] = t
    end

    addGroupRule(p, RX, -269, RW)

    groupHeading(p, RX, -284, L.SEC_HUD_INSTANCES_ALERTS, "dungeon", C.gold)

    local lLbl = UI.Text(p, 13, C.text2, "strong")
    lLbl:SetPoint("TOPLEFT", RX, -315)
    lLbl:SetText(L.PART_LOCKOUTS)

    p.lockSeg = UI.Segmented(p, RW, 24, {
        { value = "auto",   label = L.LOCK_AUTO },
        { value = "always", label = L.LOCK_ALWAYS },
        { value = "off",    label = L.LOCK_OFF },
    }, function() return ns.db.hud.lockoutDisplay end, function(v)
        ns.db.hud.lockoutDisplay = v
        changed()
    end, "stone")
    p.lockSeg:SetPoint("TOPLEFT", RX, -336)

    p.tDrop = UI.Toggle(p, RW, L.PART_DROP_ALERT, nil,
        function() return ns.db.hud.dropAlert end,
        function(v) ns.db.hud.dropAlert = v; changed() end)
    p.tDrop:SetPoint("TOPLEFT", RX, -374)

    p.dropSeg = UI.Segmented(p, RW, 24, {
        { value = 10,  label = "10g" },
        { value = 20,  label = "20g" },
        { value = 50,  label = "50g" },
        { value = 100, label = "100g" },
    }, function() return ns.db.hud.dropAlertGold end, function(v)
        ns.db.hud.dropAlertGold = v
        changed()
    end, "stone")
    p.dropSeg:SetPoint("TOPLEFT", RX, -411)

    function p:Refresh()
        local isMicro = (ns.db.hud.mode == "micro")
        local isFrameless = ns.db.hud.frameless and true or false
        p.tShow:Sync()
        p.modeSeg:Sync()
        p.scaleSl:Sync()
        p.alphaSl:SetSoftDisabled(isFrameless, L.OPT_OPACITY_FRAMELESS)
        p.tFrame:Sync()
        p.tLock:Sync()
        p.tClick:Sync()
        p.tMini:Sync()
        p.tAutoPause:Sync()
        p.microHint:SetShown(isMicro)
        for i = 1, #p.partToggles do
            local t = p.partToggles[i]
            if p.partDefs[i].tileOnly then
                t:SetSoftDisabled(isMicro)
                t:SetNote(isMicro and L.TILE_ONLY or nil)
            end
            t:Sync()
        end
        p.lockSeg:Sync()
        p.tDrop:Sync()
        p.dropSeg:SetSoftDisabled(not ns.db.hud.dropAlert)
        p.dropSeg:Sync()
    end
    return p
end

local function refreshStatusPill(clockOnly, now)
    if not statusPill or not ns.Tracker then return end
    -- Hide redundant live GPH pill on Session tab (already shown prominently in KPI 1 & KPI 4);
    -- on other tabs prefix clearly with "Live ·" so it never clashes with lifetime Avg g/h.
    if activeTab == "session" then
        if clockOnly and statusPill._tab == "session" then return end
        statusPill._tab = "session"
        statusPill:Hide()
        if shareBtn then
            local dis = not (ns.Tracker.CanShare and ns.Tracker.CanShare())
            if shareBtn._disabled ~= dis or not shareBtn:IsShown() then
                shareBtn._disabled = dis
                if shareBtn.Paint then shareBtn:Paint(shareBtn._hovered) end
            end
            shareBtn:Show()
        end
        return
    end
    if shareBtn and shareBtn:IsShown() then shareBtn:Hide() end
    if not statusPill:IsShown() then statusPill:Show() end
    local L = ns.L
    local running, _, gph, netGph, _, _, hasData, ahEst, autoPause = ns.Tracker.GetLiveRates(now)
    local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
    local state = running and "run" or ((hasData or autoPause ~= nil) and "pause" or "ready")
    local tabChanged = statusPill._tab ~= activeTab
    statusPill._tab = activeTab
    if state == "run" then
        local pillGph = useNet and netGph or gph
        local hasAH = ahEst > 0
        if clockOnly and not tabChanged and statusPill._state == "run"
            and statusPill._gph == pillGph and statusPill._hasAH == hasAH then
            return
        end
        local rateStr = ns.FormatGPH(pillGph) .. L.GPH_UNIT_SHORT .. (hasAH and "*" or "")
        if clockOnly and not tabChanged and statusPill._state == "run" and statusPill._rateStr == rateStr then
            statusPill._gph = pillGph
            return
        end
        if statusPill._state ~= "run" then
            UI.SetColor(statusPill.dot, C.ok, 1)
        end
        statusPill._state, statusPill._gph, statusPill._hasAH, statusPill._rateStr = "run", pillGph, hasAH, rateStr
        statusPill.fs:SetText((L.STATUS_LIVE_PILL or "Live · %s"):format(rateStr))
        local pc = (pillGph ~= 0) and UI.MoneyColor(pillGph, true) or C.text2
        if statusPill._col ~= pc then
            statusPill._col = pc
            statusPill.fs:SetTextColor(pc[1], pc[2], pc[3], 1)
        end
    else
        if clockOnly and not tabChanged and statusPill._state == state then return end
        statusPill._state, statusPill._gph, statusPill._hasAH, statusPill._rateStr = state, nil, nil, nil
        if state == "pause" then
            UI.SetColor(statusPill.dot, C.amber, 1)
            statusPill.fs:SetText(L.PAUSED)
            statusPill._col = C.amber
            statusPill.fs:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        else
            UI.SetColor(statusPill.dot, C.textDim, 1)
            statusPill.fs:SetText(L.READY)
            statusPill._col = C.text3
            statusPill.fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
        end
    end
    local tw = statusPill.fs.GetStringWidth and statusPill.fs:GetStringWidth() or 0
    if not ns.PlainNum(tw) or tw <= 0 then
        tw = #(statusPill.fs:GetText() or "") * 6.5
    end
    statusPill:SetWidth(math.max(66, math.min(132, math.ceil(tw) + 26)))
end

local pageBuilders = { session = buildSessionTab, stats = buildStatsTab, prices = buildPricesTab, hud = buildHudTab }

function Window.SelectTab(id)
    if not built or not pageBuilders[id] then return end
    if ns.ItemRules then ns.ItemRules.HidePopover() end
    if not pages[id] then pages[id] = pageBuilders[id](body) end
    activeTab = id
    if id ~= "session" and winDeBtn then
        ns.Disenchant.HideSecureOverlay(winDeBtn)
    end
    for k, btn in pairs(tabButtons) do
        local on = (k == id)
        if pages[k] then pages[k]:SetShown(on) end
        if btn then
            btn.line:SetShown(on)
            btn.activeBg:SetShown(on)
            btn._active = on
            if on then
                UI.SetColor(btn.hover, C.stone2, 0)
                btn.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
            else
                btn.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            end
        end
    end
    refreshStatusPill()
    if pages[id].Refresh then pages[id]:Refresh() end
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L
    frame = CreateFrame("Frame", "HIVEFarmWindow", UIParent)
    frame:SetSize(WIN_W, WIN_H)
    frame:SetPoint("CENTER", 0, 20)
    frame:SetFrameStrata("DIALOG")
    frame:Hide()
    UI.Slab(frame, C.night, 0.97, C.edge)
    UI.OuterKeyline(frame, 0.85)
    UI.MakeDraggable(frame, nil, function()
        Window.Refresh()
    end, function()
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
    end)
    frame:HookScript("OnHide", function()
        if ns.ItemRules then ns.ItemRules.HidePopover() end
        if pages and pages[activeTab] then pages[activeTab]:Hide() end
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
    end)

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "HIVEFarmWindow")
    end

    -- Topbar (44px) with Obsidian sheen, vertical brand rule, text-only tabs & live status pill
    local top = CreateFrame("Frame", nil, frame)
    top:SetPoint("TOPLEFT", 1, -1)
    top:SetPoint("TOPRIGHT", -1, -1)
    top:SetHeight(44)
    local topBg = top:CreateTexture(nil, "BACKGROUND")
    topBg:SetAllPoints(top)
    UI.SetColor(topBg, C.void, 1)
    local topSheen = UI.AddSheen(top, 22)
    topSheen:SetAlpha(0.85)
    local topDiv = top:CreateTexture(nil, "ARTWORK")
    topDiv:SetPoint("BOTTOMLEFT", 0, 0)
    topDiv:SetPoint("BOTTOMRIGHT", 0, 0)
    topDiv:SetHeight(1)
    UI.SetColor(topDiv, C.edge, 1)

    local icon = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    icon:SetPoint("LEFT", 12, 0)

    local wm = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    wm:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    ns.Media.SetHeader(top, icon, wm, "window")

    local sub = UI.Text(top, 13, C.text2, "caps")
    sub:SetPoint("LEFT", wm, "RIGHT", 7, 0)
    sub:SetText(L.ADDON_SUB)

    local brandRule = UI.VRule(top, 18)
    brandRule:SetPoint("LEFT", top, "LEFT", 166, 0)

    local close = UI.IconButton(top, 26, "close", C.text2, C.emberRim, function() frame:Hide() end, true)
    close:SetPoint("RIGHT", -10, 0)

    -- Clickable live status pill right before Close (toggles Start / Pause)
    statusPill = CreateFrame("Button", nil, top)
    statusPill:SetSize(84, 22)
    statusPill:SetPoint("RIGHT", close, "LEFT", -8, 0)
    statusPill.bg = statusPill:CreateTexture(nil, "BACKGROUND")
    statusPill.bg:SetAllPoints(statusPill)
    UI.SetColor(statusPill.bg, C.stone, 0.65)
    statusPill.border = UI.Border(statusPill, C.edge, 0.55)
    statusPill.dot = statusPill:CreateTexture(nil, "ARTWORK")
    statusPill.dot:SetSize(6, 6)
    statusPill.dot:SetPoint("LEFT", 8, 0)
    UI.SetColor(statusPill.dot, C.textDim, 1)
    statusPill.fs = UI.Text(statusPill, 12, C.text3, "num")
    statusPill.fs:SetPoint("LEFT", statusPill.dot, "RIGHT", 6, 0)
    statusPill:SetScript("OnClick", function()
        if ns.Tracker then ns.Tracker.TogglePause() end
    end)
    statusPill:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 0.90)
        self.border:SetColor(C.edge2, 0.90)
        local tip = _G.GameTooltip
        if not tip then return end
        local st = ns.Tracker and ns.Tracker.GetStats()
        local isPaused = st and (not st.running) and (st.hasData or st.autoPauseReason ~= nil)
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.SESSION_LABEL, C.gold,
            st and st.running and L.STATUS_ACTIVE or (isPaused and L.PAUSED or L.READY),
            st and st.running and C.okText or (isPaused and C.amber or C.text3))
        if st and st.hasData then
            UI.TipRow(tip, st.deductedCosts > 0 and L.KPI_NET or L.KPI_SESSION, ns.FormatGold(st.net, true), C.text2, UI.MoneyColor(st.net, false))
            if (st.demonicRuneCopper or 0) > 0 then
                UI.TipRow(tip, L.TIP_DEMONIC_RUNE_INCL:format(st.demonicRuneCount or 0), ns.FormatGold(st.demonicRuneCopper, true), C.text3, C.goldCoin)
            end
            UI.TipRow(tip, L.KPI_TIME, ns.FormatDuration(st.elapsed, true), C.text2, C.text)
            UI.TipSpacer(tip)
        end
        UI.TipHint(tip, L.TIP_KEY_LCLICK, (st and st.running) and L.BTN_PAUSE or (isPaused and L.BTN_RESUME or L.BTN_START))
        tip:Show()
    end)
    statusPill:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.stone, 0.65)
        self.border:SetColor(C.edge, 0.55)
        hideTip()
    end)
    frame.statusPill = statusPill

    -- Calm borderless ghost Share button shown in topbar on Session tab (replaces hidden statusPill slot)
    shareBtn = CreateFrame("Button", nil, top)
    shareBtn:SetHeight(22)
    shareBtn:SetPoint("RIGHT", close, "LEFT", -8, 0)
    if shareBtn.RegisterForClicks then shareBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    shareBtn.bg = shareBtn:CreateTexture(nil, "BACKGROUND")
    shareBtn.bg:SetAllPoints(shareBtn)
    UI.SetColor(shareBtn.bg, C.stone2, 0)
    shareBtn.border = UI.Border(shareBtn, C.edge2, 0)
    shareBtn.fs = UI.Text(shareBtn, 12, C.text2, "strong")
    shareBtn.fs:SetPoint("CENTER", 0, 0)
    shareBtn.fs:SetText(L.BTN_SHARE)
    local sw = shareBtn.fs.GetStringWidth and shareBtn.fs:GetStringWidth() or 0
    if not ns.PlainNum(sw) or sw <= 0 then sw = #tostring(L.BTN_SHARE or "Share") * 7 end
    shareBtn:SetWidth(math.max(58, math.ceil(sw) + 20))
    shareBtn._disabled = false
    shareBtn._hovered = false

    function shareBtn:Paint(hover)
        if self._disabled then
            UI.SetColor(self.bg, C.stone2, 0)
            self.border:SetColor(C.edge, 0)
            self.fs:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
        elseif hover then
            UI.SetColor(self.bg, C.stone2, 0.85)
            self.border:SetColor(C.edge2, 0.80)
            self.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        else
            UI.SetColor(self.bg, C.stone2, 0)
            self.border:SetColor(C.edge, 0)
            self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        end
    end
    shareBtn:Paint(false)

    shareBtn:SetScript("OnClick", function(self, btn)
        if self._disabled then return end
        local shift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
        local chan = shift and "guild" or nil
        local kind = (btn == "RightButton") and "run" or "session"
        if kind == "session" and not ns.Tracker.FormatShareText("session") then
            kind = "run"
        end
        ns.Tracker.ShareSummary(chan, kind)
    end)
    shareBtn:SetScript("OnEnter", function(self)
        self._hovered = true
        self:Paint(true)
        local tip = _G.GameTooltip
        if not tip then return end
        local chan = ns.Tracker.ResolveShareChannel(nil)
        local chanTxt = ns.Tracker.ShareChannelLabel(chan)
        local sessTxt = ns.Tracker.FormatShareText("session")
        local runTxt = ns.Tracker.FormatShareText("run")
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.SHARE_TIP_TITLE, C.gold, chanTxt, chan and C.okText or C.text3)
        if sessTxt or runTxt then
            tip:AddLine(sessTxt or runTxt, C.text[1], C.text[2], C.text[3], true)
            UI.TipSpacer(tip)
            if sessTxt then
                UI.TipHint(tip, L.TIP_KEY_LCLICK, L.SHARE_ACT_SESSION)
            elseif runTxt then
                UI.TipHint(tip, L.TIP_KEY_LCLICK, L.SHARE_ACT_RUN)
            end
            UI.TipHint(tip, L.TIP_KEY_SHIFT, L.SHARE_ACT_GUILD)
            if sessTxt and runTxt then
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.SHARE_ACT_RUN)
            end
        else
            tip:AddLine(L.SHARE_TIP_EMPTY, C.text3[1], C.text3[2], C.text3[3], true)
        end
        tip:Show()
    end)
    shareBtn:SetScript("OnLeave", function(self)
        self._hovered = false
        self:Paint(false)
        hideTip()
    end)
    shareBtn:SetScript("OnHide", function(self)
        self._hovered = false
        self:Paint(false)
        hideTip()
    end)
    frame.shareBtn = shareBtn

    -- 4 clean text-only tabs (Session / Stats / Prices / HUD)
    tabButtons = {}
    local tabDefs = {
        { id = "session", label = L.TAB_SESSION },
        { id = "stats",   label = L.TAB_STATS },
        { id = "prices",  label = L.TAB_PRICES },
        { id = "hud",     label = L.TAB_HUD },
    }
    local tabX = 180
    for i = 1, #tabDefs do
        local def = tabDefs[i]
        local b = CreateFrame("Button", nil, top)
        b.fs = UI.Text(b, 13, C.text2, "strong")
        b.fs:SetPoint("CENTER", 0, 1)
        b.fs:SetText(def.label)
        local tw = b.fs.GetStringWidth and b.fs:GetStringWidth() or 0
        if not ns.PlainNum(tw) or tw <= 0 then tw = #tostring(def.label) * 7 end
        local bw = math.max(64, math.ceil(tw) + 28)
        b:SetSize(bw, 44)
        b:SetPoint("LEFT", tabX, 0)
        tabX = tabX + bw + 2

        b.activeBg = b:CreateTexture(nil, "BACKGROUND")
        b.activeBg:SetPoint("TOPLEFT", 2, -5)
        b.activeBg:SetPoint("BOTTOMRIGHT", -2, 2)
        UI.SetColor(b.activeBg, C.stone, 0.65)
        b.activeBg:Hide()

        b.hover = b:CreateTexture(nil, "BACKGROUND", nil, 1)
        b.hover:SetPoint("TOPLEFT", 2, -5)
        b.hover:SetPoint("BOTTOMRIGHT", -2, 2)
        UI.SetColor(b.hover, C.stone2, 0)

        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 8, 0)
        b.line:SetPoint("BOTTOMRIGHT", -8, 0)
        b.line:SetHeight(2)
        UI.SetColor(b.line, C.ember, 1)
        b.line:Hide()

        b:SetScript("OnClick", function() Window.SelectTab(def.id) end)
        b:SetScript("OnEnter", function(self)
            if not self._active then
                UI.SetColor(self.hover, C.stone2, 0.65)
                self.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
            end
        end)
        b:SetScript("OnLeave", function(self)
            UI.SetColor(self.hover, C.stone2, 0)
            if not self._active then
                self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            end
        end)
        tabButtons[def.id] = b
    end

    -- Content container
    body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 0, -45)
    body:SetPoint("BOTTOMRIGHT", 0, 29)

    pages = {}

    -- Footer (28px, Regular 12px meta + ghost Quick Tour button)
    local foot = CreateFrame("Frame", nil, frame)
    foot:SetPoint("BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:SetHeight(28)
    local footBg = foot:CreateTexture(nil, "BACKGROUND")
    footBg:SetAllPoints(foot)
    UI.SetColor(footBg, C.void, 1)
    local footDiv = foot:CreateTexture(nil, "ARTWORK")
    footDiv:SetPoint("TOPLEFT", 0, 0)
    footDiv:SetPoint("TOPRIGHT", 0, 0)
    footDiv:SetHeight(1)
    UI.SetColor(footDiv, C.edge, 0.80)

    local footTxt = UI.Text(foot, 12, C.text3, "body")
    footTxt:SetPoint("LEFT", 14, 0)
    footTxt:SetText("HIVE Farm " .. ns.VERSION .. " · WoW Forever")

    local tourBtn = CreateFrame("Button", nil, foot)
    tourBtn:SetSize(88, 22)
    tourBtn:SetPoint("RIGHT", -10, 0)
    tourBtn.bg = tourBtn:CreateTexture(nil, "BACKGROUND")
    tourBtn.bg:SetAllPoints(tourBtn)
    UI.SetColor(tourBtn.bg, C.stone2, 0)
    tourBtn.fs = UI.Text(tourBtn, 12, C.text3, "strong")
    tourBtn.fs:SetPoint("CENTER", 0, 0)
    tourBtn.fs:SetText(L.BTN_TOUR)
    tourBtn:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 0.78)
        self.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
    end)
    tourBtn:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.stone2, 0)
        self.fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end)
    tourBtn:SetScript("OnClick", function()
        if ns.Tour and ns.Tour.Show then ns.Tour.Show() end
    end)
    frame.tourBtn = tourBtn

    built = true
end

function Window.Show(tab)
    if ns.ItemRules and ns.ItemRules.HidePopover then ns.ItemRules.HidePopover() end
    if not built then build() end
    if not frame then return end
    frame:Show()
    Window.SelectTab(pageBuilders[tab] and tab or activeTab)
end

function Window.ShowItemRules()
    Window.Show("prices")
    if pages and pages.prices and pages.prices.SetView then
        pages.prices.SetView("rules")
    end
end

function Window.RequestNew()
    Window.Show("session")
    if pages and pages.session then pages.session:RequestNew() end
end

function Window.Toggle(tab)
    if not built then build() end
    if not frame then return end
    if frame:IsShown() and (not tab or tab == activeTab) then
        frame:Hide()
    else
        Window.Show(tab)
    end
end

function Window.SetRunsView(mode)
    if not built or not pages or not pages.session or not pages.session.SetRunsView then return end
    pages.session.SetRunsView(mode)
end

function Window.Refresh(clockOnly, now)
    if not built or not frame or not frame:IsShown() then return end
    local t = now or ns.Now()
    refreshStatusPill(clockOnly, t)
    if clockOnly and activeTab ~= "session" and activeTab ~= "stats" then return end
    if pages[activeTab] then pages[activeTab]:Refresh(clockOnly, t) end
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() Window.Refresh() end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() Window.Refresh() end)
end)

ns.On("TRACKER_UPDATED", function() Window.Refresh() end)
ns.On("LOCKOUTS_CHANGED", function() Window.Refresh() end)
ns.On("DISENCHANT_UPDATED", function() Window.Refresh() end)
ns.On("PRICES_UPDATED", function() Window.Refresh() end)
ns.On("HUD_CHANGED", function() Window.Refresh() end)
