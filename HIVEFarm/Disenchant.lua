-- Disenchant.lua: Smart 1-click Disenchant advisor for Enchanters (WoW Forever 16001).
-- Ultra-low overhead & 100% taint-free:
--   * Caches Enchanter state, scans ONLY when session has items and bags/prices change.
--   * Strictly ignores player's own swap gear (character-bound GUID + loot receipt) & Epics.
--   * SecureActionButtonTemplate overlays parent to UIParent (never HUD/Window) with
--     RegisterStateDriver("[combat] hide; show") so HUD/Window never hit ADDON_ACTION_BLOCKED.
--   * Decrements disenchanted item on UNIT_SPELLCAST_SUCCEEDED (13262) so resulting mats don't double-count.
local _, ns = ...

local ID = ns.LootIdentity
local DE = {}
ns.Disenchant = DE

local DISENCHANT_SPELL_ID = 13262
local DISENCHANT_ICON_FALLBACK = "Interface\\Icons\\INV_Enchant_Disenchant"
local queue = {}
local pausedQueue = {}
local byKey = {}
local totalGain = 0
local cachedEnchanter = nil
local cachedSpellName = nil
local cachedSpellIcon = nil
local deferredOverlays = {}
local pendingLayouts = {}
local pendingCast, completedCast
local suppressScan = false
local FRAMELESS_SKIP_COL = { 0.86, 0.90, 0.96 }
local FRAMELESS_COUNT_COL = { 0.82, 0.86, 0.92 }
local LIVE_REFRESH_INTERVAL = 10
local opt = {
    cands = {},
    used = {},
    quotes = {},
    liveQuoteAt = {},
    pricesVer = 0,
    skipVer = 0,
    lastAppVer = -1,
    lastPricesVer = -1,
    lastSkipVer = -1,
    lastSession = nil,
    lastEnch = nil,
    lastLiveAt = nil,
    hadPendingQuote = false,
    combatDirty = false,
}
local function wipeTable(t)
    for k in pairs(t) do t[k] = nil end
    return t
end

local function byBagSlot(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

local function byGain(a, b)
    return a.gain > b.gain
end

-- A set edit can replace one offer without changing the best item or
-- total profit. The tooltip can be open on any item in the queue.
local function offersChanged(previous)
    if #previous ~= #queue then return true end
    for i = 1, #queue do
        local a, b = previous[i], queue[i]
        if a.guid ~= b.guid or a.gain ~= b.gain or a.deValue ~= b.deValue then return true end
        if i == 1 and (a.bag ~= b.bag or a.slot ~= b.slot) then return true end
    end
    return false
end

function DE.RefreshSpellCache()
    local known = false
    if C_SpellBook and type(C_SpellBook.IsSpellKnown) == "function" then
        local ok, res = pcall(C_SpellBook.IsSpellKnown, DISENCHANT_SPELL_ID)
        if ok and res == true then known = true end
    end
    if not known and type(IsPlayerSpell) == "function" then
        local ok, res = pcall(IsPlayerSpell, DISENCHANT_SPELL_ID)
        if ok and res == true then known = true end
    end
    local prev = cachedEnchanter
    cachedEnchanter = known
    if prev ~= nil and prev ~= known then
        opt.pricesVer = opt.pricesVer + 1
        wipeTable(opt.liveQuoteAt)
        opt.lastLiveAt = nil
        ns.Prices.Refresh()
    end

    local name
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        local ok, s = pcall(C_Spell.GetSpellName, DISENCHANT_SPELL_ID)
        if ok and ns.PlainStr(s) and s ~= "" then name = s end
    end
    if not name and type(GetSpellInfo) == "function" then
        local ok, s = pcall(GetSpellInfo, DISENCHANT_SPELL_ID)
        if ok and ns.PlainStr(s) and s ~= "" then name = s end
    end
    cachedSpellName = name or ns.L.DE_BTN_NAME
    cachedSpellIcon = nil
end

function DE.IsEnchanter()
    if cachedEnchanter == nil then DE.RefreshSpellCache() end
    return cachedEnchanter
end

function DE.GetSpellName()
    if not cachedSpellName then DE.RefreshSpellCache() end
    return cachedSpellName
end

function DE.GetSpellIcon()
    if cachedSpellIcon ~= nil then return cachedSpellIcon end
    local tex
    if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local ok, t = pcall(C_Spell.GetSpellTexture, DISENCHANT_SPELL_ID)
        if ok and (ns.PlainNum(t) or (ns.PlainStr(t) and t ~= "")) then tex = t end
    end
    local gst = _G.GetSpellTexture
    if not tex and type(gst) == "function" then
        local ok, t = pcall(gst, DISENCHANT_SPELL_ID)
        if ok and (ns.PlainNum(t) or (ns.PlainStr(t) and t ~= "")) then tex = t end
    end
    cachedSpellIcon = tex or DISENCHANT_ICON_FALLBACK
    return cachedSpellIcon
end

local function isEquippableGear(itemLink, itemID)
    local class = ns.Prices.GetItemClassID(itemLink, itemID)
    return class == 2 or class == 4
end

local function getSkipMap()
    if not ns.db or type(ns.db.session) ~= "table" then return nil end
    if type(ns.db.session.skipDE) ~= "table" then
        ns.db.session.skipDE = {}
    end
    return ns.db.session.skipDE
end

local itemKey = ns.Tracker.LootKey

function DE.SkipItem(key)
    if not key then return end
    local skips = getSkipMap()
    if skips then
        skips[key] = true
        opt.skipVer = opt.skipVer + 1
        DE.Scan()
    end
end

function DE.SkipNext()
    local nextItem = queue[1]
    if nextItem and nextItem.key then
        DE.SkipItem(nextItem.key)
    end
end

local function isSkippedByPriceRule(id, key)
    local r = ns.Prices.GetItemRule(id, key)
    if not r then return false end
    return r.mode == "vendor" or (r.mode == "custom" and (r.copper or 0) == 0)
end

local function quote(link, id, bound, record, refresh, scan)
    if not record then return end
    local q = ns.Prices.GetQuote(link, id, refresh, scan)
    if not q or not q.meta.saleDataReady then return nil, nil, nil, true end
    if bound and q.meta.bindType == 2 then return end
    ns.Prices.RememberQuotes(record, q)
    if q.stale or q.marketStale or q.deStatus == "stale" then return nil, nil, nil, true end
    if q.priceRule == "custom" then
        if (q.customCopper or 0) <= 0 then return end
    elseif not bound and q.meta.bindType ~= 1 and not q.hasQuote then
        return nil, nil, nil, true
    end
    -- The known part of a fresh material estimate is a lower bound. It can
    -- justify keeping the gear for disenchanting, never selling it for less.
    if ns.Prices.MeetsMinProfit(q.deValue, q.saleValue) then
        return q.meta, q.deValue, q.saleValue
    end
    if q.deStatus then return nil, nil, nil, true end
end

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

function DE.Scan(refresh)
    local session = ns.db and ns.db.session
    local sessionItems = type(session) == "table" and session.items or nil
    if not DE.IsEnchanter()
        or type(sessionItems) ~= "table"
        or not next(sessionItems)
        or not ID.HasApproved()
        or not C_Container
        or type(C_Container.GetContainerNumSlots) ~= "function" then
        opt.lastSession = nil
        opt.lastAppVer = -1
        opt.lastLiveAt = nil
        opt.hadPendingQuote = false
        opt.combatDirty = false
        wipeTable(opt.liveQuoteAt)
        if #queue > 0 then
            queue, byKey, totalGain = {}, {}, 0
            ns.Emit("DISENCHANT_UPDATED")
        end
        return queue, 0
    end

    local combat = inCombat()
    local now = type(GetTime) == "function" and GetTime() or nil
    if not ns.PlainNum(now) then now = nil end
    if session ~= opt.lastSession then
        wipeTable(opt.liveQuoteAt)
        opt.lastLiveAt = nil
        opt.hadPendingQuote = false
        opt.combatDirty = false
    end
    local liveRefresh = refresh == true
    if refresh == false and not combat then
        if opt.combatDirty then
            liveRefresh = true
            opt.combatDirty = false
        elseif now and (not opt.lastLiveAt or now - opt.lastLiveAt >= LIVE_REFRESH_INTERVAL) then
            liveRefresh = true
        end
    elseif liveRefresh and not combat then
        opt.combatDirty = false
    end

    local freshSnap = ID.IsSnapshotFresh()
    local appVer = ID.ApprovedVersion and ID.ApprovedVersion() or -1
    local hasRecipes = ns.Tracker and ns.Tracker.GetSessionCombineRecipes and ns.Tracker.GetSessionCombineRecipes()
    if refresh == false and not liveRefresh and freshSnap
        and (combat or not ns.BootyBay.Present())
        and not hasRecipes and not opt.hadCombineInput and not opt.hadPendingQuote
        and session == opt.lastSession and opt.lastEnch == true
        and appVer == opt.lastAppVer and opt.pricesVer == opt.lastPricesVer and opt.skipVer == opt.lastSkipVer then
        return DE.GetQueue()
    end

    local previous = queue
    queue, byKey, totalGain = {}, {}, 0

    local skips = getSkipMap() or {}
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    local approvedMap, bagRows = ID.ApprovedRows()
    local candidates = wipeTable(opt.cands)
    local candCount = 0
    local isCombineInput = ns.Tracker.IsCombineInput
    local hasCombineInput = false
    for guid, record in pairs(approvedMap) do
        local row = bagRows[guid]
        if row and row.bag and row.bag <= maxBag and row.count == 1 and record.count == 1 then
            local rowFresh = ID.IsRowFresh(row)
            if not rowFresh or (row.readable and not row.locked and not row.hasLoot) then
                local key = row.key
                local sessEntry = key and sessionItems[key]
                if sessEntry and not skips[key] and ID.Record(guid, key, 1)
                    and not isSkippedByPriceRule(row.id, key)
                    and isEquippableGear(row.link, row.id) then
                    candCount = candCount + 1
                    candidates[candCount] = row
                    if not hasCombineInput and isCombineInput and isCombineInput(row.id) then
                        hasCombineInput = true
                    end
                end
            end
        end
    end

    opt.hadCombineInput = hasCombineInput
    if candCount > 1 then
        table.sort(candidates, byBagSlot)
    end

    local hadPendingQuote, didLive = false, false
    if candCount > 0 then
        local usedPerKey = wipeTable(opt.used)
        local combineHold, combineWaiting, savedHold
        if hasCombineInput and ns.BagActions and ns.BagActions.GetCombineHold then
            combineHold, combineWaiting, savedHold = ns.BagActions.GetCombineHold(true, refresh == true or (refresh == false and not combat))
        end
        local scan = candCount > 1 and wipeTable(opt.quotes) or nil
        local getInfo = C_Container.GetContainerItemInfo
        for i = 1, candCount do
            local row = candidates[i]
            local bag, slot, guid = row.bag, row.slot, row.guid
            local info, readable, locked, hasLoot, isBound, link, itemID, key, sameAsRow
            if ID.IsRowFresh(row) then
                info = row.info
                readable, locked, hasLoot, isBound = row.readable, row.locked, row.hasLoot, row.bound
                link, itemID, key, sameAsRow = row.link, row.id, row.key, true
            else
                local okI, liveInfo = pcall(getInfo, bag, slot)
                if okI and ID.GUID(bag, slot) == guid then
                    info = liveInfo
                    readable = ID.Readable(info)
                    if readable then
                        locked, hasLoot, isBound = info.isLocked, info.hasLoot, info.isBound
                        link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                        itemID = info.itemID
                        sameAsRow = (link == row.link and itemID == row.id)
                        key = sameAsRow and row.key or itemKey(link, itemID)
                    end
                end
            end
            if info and readable and not locked and info.stackCount == 1 and ns.BootyBay.Allows(bag, slot) then
                local sessEntry = key and sessionItems[key] or nil
                local allowed = ID.LootedCount(sessEntry)
                local used = usedPerKey[key] or 0
                local record = sameAsRow and approvedMap[guid] or (sessEntry and ID.Record(guid, key, 1))
                local heldCombine = savedHold and savedHold[guid]
                if combineWaiting and combineWaiting[itemID] and combineWaiting[itemID] > 0 then
                    combineWaiting[itemID] = combineWaiting[itemID] - 1
                    heldCombine = true
                elseif combineHold and combineHold[itemID] and combineHold[itemID] > 0 then
                    combineHold[itemID] = combineHold[itemID] - 1
                    heldCombine = true
                end
                if not heldCombine and record and allowed > used and not hasLoot
                    and (sameAsRow or (not skips[key] and not isSkippedByPriceRule(itemID, key) and isEquippableGear(link, itemID)))
                    and not ID.QuestProtected(bag, slot) and not ID.GearProtected(bag, slot, link) then
                    local qKey = link or itemID
                    local prevLive = opt.liveQuoteAt[qKey]
                    local wantLive = refresh == true or (refresh == false and not combat and (
                        liveRefresh
                        or prevLive == nil
                        or (now ~= nil and (now - prevLive) >= LIVE_REFRESH_INTERVAL)
                    ))
                    local doRefresh = wantLive and not (scan and scan[qKey])
                    if doRefresh and scan then scan[qKey] = true end
                    local meta, deVal, altVal, pendingQuote = quote(link, itemID, isBound, record, doRefresh, scan)
                    if doRefresh and sessEntry and ns.Tracker.SyncEntryPrice then
                        ns.Tracker.SyncEntryPrice(key, scan)
                    end
                    if pendingQuote then
                        hadPendingQuote = true
                        opt.liveQuoteAt[qKey] = nil
                    elseif doRefresh then
                        didLive = true
                        opt.liveQuoteAt[qKey] = now or 0
                    end
                    if meta then
                        local gain = deVal - altVal
                        local gainPct = (altVal > 0) and math.floor((gain * 100) / altVal + 0.5) or nil
                        local cand = {
                            guid = guid, stackCount = 1,
                            bag = bag,
                            slot = slot,
                            key = key,
                            link = link,
                            id = itemID,
                            name = meta.name,
                            icon = meta.icon or 134400,
                            quality = meta.quality,
                            itemLevel = meta.itemLevel,
                            classID = meta.classID,
                            deValue = deVal,
                            altValue = altVal,
                            gain = gain,
                            gainPct = gainPct,
                        }
                        usedPerKey[key] = used + 1
                        queue[#queue + 1] = cand
                        if not byKey[key] then byKey[key] = cand end
                        totalGain = totalGain + gain
                    end
                end
            end
        end
        wipeTable(candidates)
        wipeTable(usedPerKey)
        if scan then wipeTable(scan) end
    end

    if #queue > 1 then
        table.sort(queue, byGain)
    end

    opt.lastSession = session
    opt.lastEnch = true
    opt.lastAppVer = freshSnap and appVer or -1
    opt.lastPricesVer = opt.pricesVer
    opt.lastSkipVer = opt.skipVer
    opt.hadPendingQuote = hadPendingQuote
    if didLive or (liveRefresh and not combat and candCount == 0) then
        opt.lastLiveAt = now
    end

    if offersChanged(previous) then ns.Emit("DISENCHANT_UPDATED") end
    return DE.GetQueue()
end

function DE.GetQueue()
    if not ns.Tracker.CanProcessLoot() then return pausedQueue, 0 end
    return queue, totalGain
end

function DE.GetCandidate(key)
    return key and ns.Tracker.CanProcessLoot() and byKey[key] or nil
end

local PALETTE = ns.UI.COLOR
local DE_THEME = {
    bg = PALETTE.stone2,
    bgAlpha = 0.90,
    hoverBg = PALETTE.stone3,
    border = PALETTE.edge,
    borderAlpha = 0.80,
    hoverBorder = PALETTE.text3,
    hoverBorderAlpha = 0.95,
    icon = "disenchant",
    useSpellIcon = true,
    icoCol = PALETTE.text2,
    textCol = PALETTE.text,
}
DE.THEME = DE_THEME

-- A cast produces one material stack. Chat, the bag change and the spell
-- result can arrive in any order. Keep the receipt on the verified target
-- until *both* success and consumption are known, even while resting.
local function currentCast(s)
    local cast = pendingCast or completedCast
    if cast and cast.session == s and (cast.origin or cast.drops) and ns.Now() <= cast.expires then return cast end
end

-- A cast from the spellbook or a macro never names its target. Remember every
-- proven drop, then the one missing afterwards was it. If none is missing the
-- player used older gear, and its materials aren't loot from this session.
local function manualCast(guid)
    local s = ns.db.session
    if not ns.Tracker.CanProcessLoot() or currentCast(s) then return end
    local drops = {}
    local approved, rows = ID.ApprovedRows()
    for itemGUID, record in pairs(approved or {}) do
        local row = rows and rows[itemGUID]
        if row and row.bag and row.count == 1 and record.count == 1 and s.items[row.key]
            and isEquippableGear(row.link, row.id) then
            local meta = ns.Prices.GetItemMeta(row.link, row.id)
            drops[#drops + 1] = {
                guid = itemGUID, stackCount = 1, bag = row.bag, slot = row.slot, key = row.key, id = row.id,
                quality = meta and meta.quality, classID = meta and meta.classID, itemLevel = meta and meta.itemLevel,
                origin = record,
            }
        end
    end
    -- A lock update during the cast is not consumption. Keep only the
    -- GUIDs of older single items, never their slots or any action rights.
    local others = {}
    for itemGUID, row in pairs(ID.BagRows()) do
        if row.count == 1 and not (approved and approved[itemGUID]) then others[#others + 1] = itemGUID end
    end
    completedCast = nil
    pendingCast = { drops = drops, guid = guid, session = s, expires = ns.Now() + 6,
        others = others, vendor = ns.VendorReceipts.BeginDisenchant() }
end

local function castTarget(cast)
    if cast.item then return ID.Consumed(cast.item, 1) end
    local found
    for _, item in ipairs(cast.drops) do
        if ID.Consumed(item, 1) then
            if found then return false end
            found = item
        end
    end
    if not found then return false end
    cast.item, cast.origin = found, found.origin
    return true
end

local function approxEq(a, b)
    return a ~= nil and b ~= nil and math.abs(a - b) <= 1e-4
end

local function refitFont(fs)
    if fs and fs._farmSz then
        ns.Media.SetFont(fs, fs._farmSz, fs._farmStyle, fs._farmFlags, fs._farmCustomFace)
    end
end

local function refitButton(btn)
    if btn.vecIco then ns.Media.FitIcon(btn.vecIco) end
    if btn.skipBtn and btn.skipBtn.ico then ns.Media.FitIcon(btn.skipBtn.ico) end
    refitFont(btn.label)
    refitFont(btn.valFs)
    refitFont(btn.countFs)
end

local function skipButtonTarget(b)
    if b and b._targetKey then
        DE.SkipItem(b._targetKey)
    else
        DE.SkipNext()
    end
end

local function isFrameHovered(f)
    if not f or not f:IsShown() then return false end
    if f.IsVisible and not f:IsVisible() then return false end
    if not f._hovered then return false end
    if type(f.IsMouseOver) == "function" then
        local ok, over = pcall(f.IsMouseOver, f)
        if ok and type(over) == "boolean" then
            return over
        end
    end
    return true
end

-- Strictly out-of-combat secure overlay hide (safe to call on OnDragStart / Window:OnHide).
function DE.HideSecureOverlay(btn)
    if not btn then return end
    pendingLayouts[btn] = nil
    if inCombat() then
        deferredOverlays[btn] = { visible = false }
        return
    end
    deferredOverlays[btn] = nil
    if not btn._driverRegistered and not btn._target and not btn:IsShown() then return end
    if btn._driverRegistered and type(UnregisterStateDriver) == "function" then
        pcall(UnregisterStateDriver, btn, "visibility")
        btn._driverRegistered = false
    end
    if btn.SetAttribute then
        btn:SetAttribute("type1", nil)
        btn:SetAttribute("macrotext1", nil)
        btn:SetAttribute("spell1", nil)
        btn:SetAttribute("target-bag1", nil)
        btn:SetAttribute("target-slot1", nil)
    end
    btn._targetKey, btn._target, btn._onLeftClick = nil, nil, nil
    btn._mode, btn._actionMode, btn._lastMacro, btn._lastDisabled = nil, nil, nil, nil
    btn._onRightClick = nil
    btn._onTooltip = nil
    btn._onSkip = nil
    btn._onSkipTooltip = nil
    btn._hovered = false
    btn._lastW = nil
    btn._lastH = nil
    btn._lastLeft = nil
    btn._lastBottom = nil
    btn._lastStrata = nil
    btn._lastLvl = nil
    btn._lastSkipOn = nil
    btn._lastSkipW = nil
    btn._lastSkipH = nil
    btn._lastSkipIco = nil
    btn._specReady = nil
    if btn.skipBtn then btn.skipBtn._hovered = false end
    if btn._resetVisuals then btn._resetVisuals() end
    if _G.GameTooltip and _G.GameTooltip.IsOwned then
        if _G.GameTooltip:IsOwned(btn) or (btn.skipBtn and _G.GameTooltip:IsOwned(btn.skipBtn)) then
            _G.GameTooltip:Hide()
        end
    end
    btn:Hide()
end

local function copySpec(spec)
    if type(spec) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(spec) do out[k] = v end
    return out
end

-- Positions & arms a UIParent-parented SecureActionButton with a macro spec (DE or Open mode).
-- Never touches protected frames in combat; auto-hides via SecureStateDriver on entering combat.
function DE.SyncSecureMacro(btn, slot, visible, strata, spec, retried)
    if not btn then return false end
    pendingLayouts[btn] = nil
    if inCombat() then
        deferredOverlays[btn] = { slot = slot, visible = visible and true or false, strata = strata, spec = copySpec(spec) }
        return false
    end
    deferredOverlays[btn] = nil

    if not visible or type(spec) ~= "table" or not spec.target or not slot or ID.Blocked() then
        DE.HideSecureOverlay(btn)
        return false
    end

    -- Forever returns nil on success. Never arm an overlay without its
    -- combat hide driver. The next out-of-combat sync can try again.
    if not btn._driverRegistered then
        local ok, result = pcall(RegisterStateDriver, btn, "visibility", "[combat] hide; show")
        if not ok or result == false then
            if type(UnregisterStateDriver) == "function" then pcall(UnregisterStateDriver, btn, "visibility") end
            DE.HideSecureOverlay(btn)
            return false
        end
        btn._driverRegistered = true
    end

    -- Compute sub-pixel-accurate screen placement on UIParent at slot's effective scale
    local parentEff = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    local slotEff = (slot.GetEffectiveScale and slot:GetEffectiveScale()) or parentEff
    local relScale = (parentEff > 0) and (slotEff / parentEff) or 1
    if relScale > 0 and btn.SetScale and not approxEq(btn._lastScale, relScale) then
        btn:SetScale(relScale)
        btn._lastScale = relScale
        refitButton(btn)
    end

    local w = (slot.GetWidth and slot:GetWidth()) or btn._defaultW or 200
    local h = (slot.GetHeight and slot:GetHeight()) or btn._defaultH or 24
    if w > 0 and h > 0 and (not approxEq(btn._lastW, w) or not approxEq(btn._lastH, h)) then
        btn:SetSize(w, h)
        btn._width = w
        btn._height = h
        btn._lastW = w
        btn._lastH = h
    end

    if slot.GetLeft and slot.GetBottom then
        local left, bottom = slot:GetLeft(), slot:GetBottom()
        if ns.PlainNum(left) and ns.PlainNum(bottom) then
            if not approxEq(btn._lastLeft, left) or not approxEq(btn._lastBottom, bottom) then
                btn:ClearAllPoints()
                btn:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
                btn._lastLeft = left
                btn._lastBottom = bottom
            end
        else
            -- The same physical slot can switch to junk while layout is pending.
            -- A hide or newer sync cancels this one-shot retry, even in combat.
            DE.HideSecureOverlay(btn)
            if not retried and C_Timer and type(C_Timer.After) == "function" then
                local request = copySpec(spec)
                pendingLayouts[btn] = request
                C_Timer.After(0, function()
                    if pendingLayouts[btn] ~= request then return end
                    pendingLayouts[btn] = nil
                    if slot:IsVisible() then
                        DE.SyncSecureMacro(btn, slot, true, strata, request, true)
                    end
                end)
            end
            return false
        end
    end

    if strata and btn.SetFrameStrata and btn._lastStrata ~= strata then
        btn:SetFrameStrata(strata)
        btn._lastStrata = strata
    end
    if btn.SetFrameLevel and slot.GetFrameLevel then
        local lvl = (slot:GetFrameLevel() or 5) + 5
        if btn._lastLvl ~= lvl then
            btn:SetFrameLevel(lvl)
            if btn.skipBtn and btn.skipBtn.SetFrameLevel then
                btn.skipBtn:SetFrameLevel(lvl + 2)
            end
            btn._lastLvl = lvl
        end
    end

    if btn.ApplySpec then
        local specFl = spec.frameless and true or false
        local specSkip = spec.onSkip ~= nil
        local specTheme = spec.theme or DE_THEME
        local specMode = spec.mode or "disenchant"
        if btn._specReady
            and btn._specMode == specMode and btn._specTheme == specTheme
            and btn._specFrameless == specFl and btn._specIcon == spec.icon
            and btn._specLabel == spec.label and btn._specValCol == spec.valCol
            and btn._specSkip == specSkip and btn._specW == w and btn._specH == h then
            local valChanged = btn._specVal ~= spec.valText
            local cntChanged = btn._specCount ~= spec.countText
            if not valChanged and not cntChanged then
                btn._onLeftClick = spec.onLeftClick
                btn._onRightClick = spec.onRightClick
                btn._onTooltip = spec.onTooltip
                btn._onSkip = spec.onSkip
                btn._onSkipTooltip = spec.onSkipTooltip
            else
                local hadVal = btn._specVal ~= nil and btn._specVal ~= ""
                local hasVal = spec.valText ~= nil and spec.valText ~= ""
                local hadCnt = btn._specCount ~= nil and btn._specCount ~= ""
                local hasCnt = spec.countText ~= nil and spec.countText ~= ""
                if hadVal == hasVal and hadCnt == hasCnt then
                    if valChanged and hasVal then btn.valFs:SetText(spec.valText) end
                    if cntChanged and hasCnt then btn.countFs:SetText(spec.countText) end
                    btn._specVal, btn._specCount = spec.valText, spec.countText
                    btn._onLeftClick = spec.onLeftClick
                    btn._onRightClick = spec.onRightClick
                    btn._onTooltip = spec.onTooltip
                    btn._onSkip = spec.onSkip
                    btn._onSkipTooltip = spec.onSkipTooltip
                else
                    btn:ApplySpec(spec)
                    btn._specVal, btn._specCount = spec.valText, spec.countText
                end
            end
        else
            btn:ApplySpec(spec)
            btn._specReady = true
            btn._specMode, btn._specTheme, btn._specFrameless = specMode, specTheme, specFl
            btn._specIcon, btn._specLabel = spec.icon, spec.label
            btn._specVal, btn._specValCol, btn._specCount = spec.valText, spec.valCol, spec.countText
            btn._specSkip, btn._specW, btn._specH = specSkip, w, h
        end
    end

    local item = spec.target
    local disabled = spec.disabled and true or false
    local changed = not btn._target or btn._target.guid ~= item.guid or btn._target.bag ~= item.bag
        or btn._target.slot ~= item.slot or btn._target.stackCount ~= item.stackCount or btn._actionMode ~= spec.mode
        or btn._lastMacro ~= spec.macro or btn._lastDisabled ~= disabled
    local refreshTip = changed or btn._target.gain ~= item.gain or btn._target.altValue ~= item.altValue
        or btn._lastCooldown ~= item.cooldownRem or btn._lastStage ~= item.stage
        or btn._lastCount ~= spec.countText or btn._lastValue ~= spec.valText
    if changed then
        -- SecureTemplates targets the bag slot only while an item-targeting spell is active.
        -- Never follow a failed /cast with an unconditional /use on equipment.
        local de = spec.mode == "disenchant"
        if disabled then
            btn:SetAttribute("type1", nil)
            btn:SetAttribute("spell1", nil)
            btn:SetAttribute("target-bag1", nil)
            btn:SetAttribute("target-slot1", nil)
            btn:SetAttribute("macrotext1", nil)
        else
            btn:SetAttribute("type1", de and "spell" or "macro")
            btn:SetAttribute("spell1", de and DISENCHANT_SPELL_ID or nil)
            btn:SetAttribute("target-bag1", de and item.bag or nil)
            btn:SetAttribute("target-slot1", de and item.slot or nil)
            btn:SetAttribute("macrotext1", spec.macro)
        end
        btn._actionMode = spec.mode
        btn._lastMacro = spec.macro
        btn._lastDisabled = disabled
    end
    btn._targetKey, btn._target = item.key, item
    btn._lastCooldown, btn._lastStage = item.cooldownRem, item.stage
    btn._lastCount, btn._lastValue = spec.countText, spec.valText
    if not btn:IsShown() then
        btn:Show()
    end
    if refreshTip and _G.GameTooltip and _G.GameTooltip.IsOwned then
        local tip = _G.GameTooltip
        if tip:IsOwned(btn) then
            local showTip = btn._onTooltip or DE.ShowTooltip
            showTip(btn)
        elseif btn.skipBtn and tip:IsOwned(btn.skipBtn) then
            if btn._onSkipTooltip then btn._onSkipTooltip(btn.skipBtn) else tip:Hide() end
        end
    end
    return true
end

local overlaySpec = {
    mode = "disenchant",
    onSkip = skipButtonTarget,
}

-- Positions & arms a UIParent-parented SecureActionButton for the next Disenchant candidate.
function DE.SyncSecureOverlay(btn, slot, visible, strata, label, valText, valCol, frameless, countText)
    if not btn then return false end
    pendingLayouts[btn] = nil
    if inCombat() then
        deferredOverlays[btn] = {
            slot = slot, visible = visible and true or false, strata = strata,
            label = label, valText = valText, valCol = valCol, frameless = frameless, countText = countText,
        }
        return false
    end

    local nextItem = queue[1]
    if not visible or not nextItem or not slot then
        DE.HideSecureOverlay(btn)
        return false
    end

    overlaySpec.target = nextItem
    overlaySpec.label = label
    overlaySpec.valText = valText
    overlaySpec.valCol = valCol
    overlaySpec.countText = countText
    overlaySpec.frameless = frameless
    overlaySpec.onSkipTooltip = DE.ShowSkipTooltip
    return DE.SyncSecureMacro(btn, slot, true, strata, overlaySpec)
end

function DE.CreateSecureButton(name, width, height, hudFont, actionOnly)
    if inCombat() then return nil end
    local UI = ns.UI
    local C = UI.COLOR
    local btn = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    if hudFont then btn._farmHudFont = true end
    btn:SetSize(width, height)
    btn._defaultW = width
    btn._defaultH = height
    btn._width = width
    btn._height = height
    btn._mode = "disenchant"
    btn._theme = DE_THEME
    btn._frameless = false
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if btn.SetAttribute then
        btn:SetAttribute("useOnKeyDown", false)
    end
    btn:Hide()
    -- A standalone click surface can supply its own unprotected visuals.
    if actionOnly then return btn end

    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetAllPoints(btn)
    UI.SetColor(btn.bg, DE_THEME.bg, DE_THEME.bgAlpha)
    btn.border = UI.Border(btn, DE_THEME.border, DE_THEME.borderAlpha)

    -- Separate Blizzard-icon vs addon-TRILINEAR texture objects so neither ever switches filter mode
    btn.spellIco = UI.Unsnap(btn:CreateTexture(nil, "ARTWORK"))
    btn.spellIco:SetSize(16, 16)
    btn.spellIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.icoKeyline = btn:CreateTexture(nil, "BORDER")
    btn.icoKeyline:SetPoint("TOPLEFT", btn.spellIco, "TOPLEFT", -1, 1)
    btn.icoKeyline:SetPoint("BOTTOMRIGHT", btn.spellIco, "BOTTOMRIGHT", 1, -1)
    btn.icoKeyline:SetColorTexture(0, 0, 0, 0.9)

    btn.vecIco = UI.Unsnap(btn:CreateTexture(nil, "ARTWORK"))
    btn.vecIco:SetSize(12, 12)
    btn.vecIco:Hide()

    btn.ico = btn.spellIco
    btn._icoSize = 16

    local function applyIcon(self, th, spec)
        local blizzTex = (spec and spec.icon)
            or (th and th.blizzIcon)
            or (th and th.useSpellIcon and DE.GetSpellIcon())
            or nil
        if blizzTex then
            local bh = self._height or self._defaultH or height
            local sz = (ns.PlainNum(bh) and bh <= 24) and 15 or 16
            self._icoSize = sz
            self.spellIco:SetSize(sz, sz)
            ns.Media.SetTex(self.spellIco, blizzTex)
            self.spellIco:SetVertexColor(1, 1, 1, 1)
            self.spellIco:Show()
            self.icoKeyline:Show()
            self.vecIco:Hide()
            self.ico = self.spellIco
        else
            self._icoSize = 12
            ns.Media.SetIcon(self.vecIco, (th and th.icon) or DE_THEME.icon)
            local ic = (th and th.icoCol) or DE_THEME.icoCol
            self.vecIco:SetVertexColor(ic[1], ic[2], ic[3], 1)
            self.vecIco:Show()
            self.spellIco:Hide()
            self.icoKeyline:Hide()
            self.ico = self.vecIco
        end
    end
    applyIcon(btn, DE_THEME, nil)

    btn.label = UI.Text(btn, 13, DE_THEME.textCol, "strong")
    btn.valFs = UI.Text(btn, 13, C.gold, "num")
    btn.valFs:SetJustifyH("RIGHT")
    btn.valFs:Hide()
    btn.countFs = UI.Text(btn, 13, C.text2, "num")
    btn.countFs:SetJustifyH("RIGHT")
    btn.countFs:Hide()

    -- Crisp vector [×] skip control on the right edge (strictly touched out of combat via SyncSecureMacro)
    btn.skipSep = btn:CreateTexture(nil, "ARTWORK")
    btn.skipSep:SetSize(1, math.max(10, height - 10))
    btn.skipSep:Hide()

    local skipBtn = CreateFrame("Button", nil, btn)
    skipBtn:SetSize(28, math.max(20, height))
    skipBtn:EnableMouse(true)
    skipBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    skipBtn.bg = skipBtn:CreateTexture(nil, "BACKGROUND")
    skipBtn.bg:SetAllPoints(skipBtn)
    UI.SetColor(skipBtn.bg, C.emberSol, 0)
    skipBtn.border = UI.Border(skipBtn, C.emberRim, 0)
    skipBtn.ico = UI.Unsnap(skipBtn:CreateTexture(nil, "ARTWORK"))
    skipBtn.ico:SetSize(14, 14)
    skipBtn.ico:SetPoint("CENTER", 0, 0)
    ns.Media.SetIcon(skipBtn.ico, "chevron-right")
    skipBtn:Hide()
    btn.skipBtn = skipBtn

    local function restAlphas(self, th)
        if self._frameless then return 0, 0 end
        return th.bgAlpha or DE_THEME.bgAlpha, th.borderAlpha or DE_THEME.borderAlpha
    end

    local function paintBtn(hover)
        local th = btn._theme or DE_THEME
        if hover then
            if btn._frameless then
                local tc = th.framelessHoverCol or th.hoverTextCol or C.white
                btn.label:SetTextColor(tc[1], tc[2], tc[3], 1)
            else
                UI.SetColor(btn.bg, th.hoverBg or DE_THEME.hoverBg, 1)
                btn.border:SetColor(th.hoverBorder or DE_THEME.hoverBorder, th.hoverBorderAlpha or 0.95)
                local tc = th.hoverTextCol or th.textCol or DE_THEME.textCol
                btn.label:SetTextColor(tc[1], tc[2], tc[3], 1)
            end
        else
            local bgA, bdA = restAlphas(btn, th)
            UI.SetColor(btn.bg, th.bg or DE_THEME.bg, bgA)
            btn.border:SetColor(th.border or DE_THEME.border, bdA)
            local tc = th.textCol or DE_THEME.textCol
            btn.label:SetTextColor(tc[1], tc[2], tc[3], 1)
        end
    end

    local function paintSkip(hover)
        local restCol = btn._frameless and FRAMELESS_SKIP_COL or C.text2
        if hover then
            UI.SetColor(skipBtn.bg, C.stone3, btn._frameless and 0.72 or 0.85)
            skipBtn.border:SetColor(C.edge2, btn._frameless and 0.85 or 0.80)
            skipBtn.ico:SetVertexColor(C.white[1], C.white[2], C.white[3], 1)
            btn.skipSep:SetAlpha(0)
        else
            UI.SetColor(skipBtn.bg, C.stone3, 0)
            skipBtn.border:SetColor(C.edge2, 0)
            skipBtn.ico:SetVertexColor(restCol[1], restCol[2], restCol[3], btn._frameless and 0.95 or 0.88)
            btn.skipSep:SetAlpha(1)
        end
    end
    paintSkip(false)
    btn._resetVisuals = function()
        paintBtn(false)
        paintSkip(false)
    end

    skipBtn:SetScript("OnEnter", function(self)
        self._hovered = true
        paintSkip(true)
        if btn._onSkipTooltip then
            btn._onSkipTooltip(self)
        end
    end)
    skipBtn:SetScript("OnLeave", function(self)
        self._hovered = false
        paintSkip(false)
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    skipBtn:SetScript("OnHide", function(self)
        self._hovered = false
        paintSkip(false)
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            _G.GameTooltip:Hide()
        end
    end)
    local function rememberTarget(self)
        -- The countdown updates its candidate in place between down and up.
        self._pressedItem = copySpec(btn._target)
        self._pressedMode, self._pressedDisabled = btn._actionMode, btn._lastDisabled
    end
    local function targetUnchanged(self)
        local before, now = self._pressedItem, btn._target
        local sameAction = self._pressedMode == btn._actionMode and self._pressedDisabled == btn._lastDisabled
        self._pressedItem, self._pressedMode, self._pressedDisabled = nil, nil, nil
        return not before or (sameAction and now and before.guid == now.guid and before.bag == now.bag
            and before.slot == now.slot and before.stackCount == now.stackCount
            and before.stage == now.stage and before.gain == now.gain and before.altValue == now.altValue)
    end
    btn:HookScript("OnMouseDown", rememberTarget)
    skipBtn:HookScript("OnMouseDown", rememberTarget)
    skipBtn:SetScript("OnClick", function(self)
        if inCombat() or not targetUnchanged(self) then return end
        local fn = btn._onSkip
        if fn then fn(btn) end
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            if btn:IsShown() and btn._onSkipTooltip and #queue > 0 then
                btn._onSkipTooltip(self)
            else
                _G.GameTooltip:Hide()
            end
        end
    end)

    local function syncSkipGeometry(self)
        local bh = self._height or self._defaultH or height
        local bw = self._width or width
        local compactBtn = (ns.PlainNum(bw) and bw <= 110)
        if self._onSkip then
            local rowH = ns.PlainNum(bh) and bh or height
            local skipW = (rowH <= 22) and 22 or ((rowH <= 24) and 24 or 28)
            local skipH = math.max(20, rowH)
            local icoSz = (rowH <= 22) and 12 or 14
            if self._lastSkipOn ~= true or self._lastSkipW ~= skipW
                or self._lastSkipH ~= skipH or self._lastSkipIco ~= icoSz then
                self.skipBtn:SetSize(skipW, skipH)
                self.skipBtn:ClearAllPoints()
                self.skipBtn:SetPoint("RIGHT", self, "RIGHT", 0, 0)
                self.skipBtn.ico:SetSize(icoSz, icoSz)
                ns.Media.FitIcon(self.skipBtn.ico)
                self.skipSep:SetSize(1, math.max(10, rowH - 10))
                self.skipSep:ClearAllPoints()
                self.skipSep:SetPoint("RIGHT", self.skipBtn, "LEFT", 0, 0)
                self._lastSkipOn = true
                self._lastSkipW = skipW
                self._lastSkipH = skipH
                self._lastSkipIco = icoSz
            end
            if not self.skipBtn:IsShown() then self.skipBtn:Show() end
            UI.SetColor(self.skipSep, C.edge2, 0.80)
            self.skipSep:SetShown(not self._frameless)
            return -(skipW + (compactBtn and 5 or 7)), skipW + 2
        end
        self._lastSkipOn = false
        if self.skipBtn:IsShown() then self.skipBtn:Hide() end
        self.skipSep:Hide()
        return -10, 0
    end

    function btn:SetLabelText(text, valText, valCol, countText)
        local t = text or ""
        local bh = self._height or self._defaultH or height
        local fsz = (ns.PlainNum(bh) and bh <= 24) and 12 or 13
        UI.SetFloatingLegibility(self.label, self._frameless, fsz, "strong")
        UI.SetFloatingLegibility(self.valFs, self._frameless, fsz, "num")
        UI.SetFloatingLegibility(self.countFs, self._frameless, fsz, "num")
        self.label:SetText(t)
        local bw = self._width or width
        local icoW = self._icoSize or 16
        local compactBtn = (ns.PlainNum(bw) and bw <= 110)
        local leftPad = compactBtn and 6 or 9
        local icoGap = compactBtn and 4 or 6
        local rightInset, skipReserve = syncSkipGeometry(self)
        if valText and valText ~= "" then
            self.valFs:SetText(valText)
            local vc = valCol or C.gold
            self.valFs:SetTextColor(vc[1], vc[2], vc[3], 1)
            self.valFs:ClearAllPoints()
            self.valFs:SetPoint("RIGHT", self, "RIGHT", rightInset, 0)
            self.valFs:Show()
            local leftAnchor = self.valFs
            if countText and countText ~= "" then
                self.countFs:SetText(countText)
                local cc = self._frameless and FRAMELESS_COUNT_COL or C.text2
                self.countFs:SetTextColor(cc[1], cc[2], cc[3], 1)
                self.countFs:ClearAllPoints()
                self.countFs:SetPoint("RIGHT", self.valFs, "LEFT", -6, 0)
                self.countFs:Show()
                leftAnchor = self.countFs
            else
                self.countFs:SetText("")
                self.countFs:Hide()
            end
            self.ico:ClearAllPoints()
            self.ico:SetPoint("LEFT", self, "LEFT", leftPad, 0)
            self.label:ClearAllPoints()
            self.label:SetPoint("LEFT", self.ico, "RIGHT", icoGap, 0)
            self.label:SetPoint("RIGHT", leftAnchor, "LEFT", -icoGap, 0)
            self.label:SetJustifyH("LEFT")
            self.label:SetWordWrap(false)
            return
        elseif countText and countText ~= "" then
            self.valFs:Hide()
            self.countFs:SetText(countText)
            local cc = self._frameless and FRAMELESS_COUNT_COL or C.text2
            self.countFs:SetTextColor(cc[1], cc[2], cc[3], 1)
            self.countFs:ClearAllPoints()
            self.countFs:SetPoint("RIGHT", self, "RIGHT", rightInset, 0)
            self.countFs:Show()
            self.ico:ClearAllPoints()
            self.ico:SetPoint("LEFT", self, "LEFT", leftPad, 0)
            self.label:ClearAllPoints()
            self.label:SetPoint("LEFT", self.ico, "RIGHT", icoGap, 0)
            self.label:SetPoint("RIGHT", self.countFs, "LEFT", -icoGap, 0)
            self.label:SetJustifyH("LEFT")
            self.label:SetWordWrap(false)
            return
        end
        self.valFs:Hide()
        self.countFs:SetText("")
        self.countFs:Hide()
        self.label:SetJustifyH("CENTER")
        local rawW = self.label.GetStringWidth and self.label:GetStringWidth() or 0
        local estW = (rawW and rawW > 0) and rawW or (#t * 6.5)
        local tw = math.max(18, math.ceil(estW))
        local total = icoW + icoGap + tw
        local availW = math.max(total, (ns.PlainNum(bw) and bw or width) - skipReserve)
        local startX = math.max(8, math.floor((availW - total) / 2))
        self.ico:ClearAllPoints()
        self.ico:SetPoint("LEFT", self, "LEFT", startX, 0)
        self.label:ClearAllPoints()
        self.label:SetPoint("LEFT", self.ico, "RIGHT", icoGap, 0)
    end

    function btn:ApplySpec(spec)
        local th = (spec and spec.theme) or DE_THEME
        self._mode = (spec and spec.mode) or "disenchant"
        self._theme = th
        self._frameless = spec and spec.frameless and true or false
        self._onLeftClick = spec and spec.onLeftClick or nil
        self._onRightClick = spec and spec.onRightClick or nil
        self._onTooltip = spec and spec.onTooltip or nil
        self._onSkip = spec and spec.onSkip or nil
        UI.FloatingShade(self.skipBtn, self.skipBtn.ico, self._frameless and self._onSkip ~= nil)
        self._onSkipTooltip = spec and spec.onSkipTooltip or nil
        applyIcon(self, th, spec)
        if spec and spec.label ~= nil then
            self:SetLabelText(spec.label, spec.valText, spec.valCol, spec.countText)
        else
            syncSkipGeometry(self)
        end
        local skipHov = (self._onSkip ~= nil) and isFrameHovered(self.skipBtn)
        local btnHov = (not skipHov) and isFrameHovered(self)
        self.skipBtn._hovered = skipHov
        self._hovered = btnHov
        paintBtn(btnHov)
        paintSkip(skipHov)
    end

    btn:SetScript("OnEnter", function(self)
        self._hovered = true
        paintBtn(true)
        if self._onTooltip then
            self._onTooltip(self)
        else
            DE.ShowTooltip(self)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self._hovered = false
        paintBtn(false)
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    btn:SetScript("OnHide", function(self)
        self._hovered = false
        paintBtn(false)
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            _G.GameTooltip:Hide()
        end
    end)
    -- Validate immediately before the hardware action. A delayed bag event may still be pending.
    local function validTarget(self)
        local item = self._target
        if not item or not ns.Tracker.CanProcessLoot() or ID.Blocked() or ID.CursorBusy() then return false end
        if self._mode == "combine" then return ns.BagActions.CanCombine(item) end
        if not ID.Owns(item.guid, item.key, item.stackCount) then return false end
        local info = ID.Live(item)
        if not info then return false end
        if self._mode == "open" then return ns.BagActions.CanOpen(item, info) end
        -- Both secure buttons share one receipt. Never replace a cast that
        -- is still waiting for its result, bag update or material message.
        -- One from the spellbook is done once its materials are in: a drop
        -- would have been matched by now, so it was older gear.
        local manual = pendingCast and pendingCast.drops and pendingCast.success and pendingCast.link
        if currentCast(ns.db.session) and not manual then return false end
        -- Even when this drop's DE quote is unchanged, its partner may
        -- have become unavailable or made combining the pair worthwhile.
        if ns.Tracker.IsCombineInput(item.id) then
            DE.Scan(true)
            if self._mode ~= "disenchant" or not self._target or self._target.guid ~= item.guid then return false end
        end
        if not queue[1] or queue[1].guid ~= item.guid or isSkippedByPriceRule(item.id, item.key) then return false end
        if not DE.IsEnchanter() or not isEquippableGear(item.link, item.id) then return false end
        if info.hasLoot or ID.QuestProtected(item.bag, item.slot) or ID.GearProtected(item.bag, item.slot, info.hyperlink) then return false end
        local _, de, alt = quote(item.link, item.id, info.isBound, ID.Origin(item), true)
        return de == item.deValue and alt == item.altValue and ns.BootyBay.Allows(item.bag, item.slot)
    end
    local function cancelClick(self)
        local bagAct = self._mode == "open" or self._mode == "combine"
        local combine = self._mode == "combine"
        self._cancelClick = true
        opt.skipVer = opt.skipVer + 1
        DE.HideSecureOverlay(self)
        -- Refresh the relevant queue after the cancelled hardware event.
        -- Even an unchanged target needs its hidden overlay back.
        C_Timer.After(0, function()
            if bagAct then
                if combine then DE.Scan(true) end
                ns.BagActions.ScanHudActions(true, true)
            else
                -- A provider can reprice more than the pressed item without
                -- emitting PRICES_UPDATED. Refresh the next offer as well.
                DE.Scan(true)
                if ns.Tracker.GetSessionCombineRecipes() then ns.BagActions.ScanHudActions(true, true) end
                ns.Emit("DISENCHANT_UPDATED")
            end
        end)
    end
    btn:SetScript("PreClick", function(self, mouseBtn)
        if inCombat() then return end
        if not targetUnchanged(self) then return cancelClick(self) end
        if self._lastDisabled and mouseBtn == "LeftButton" then return end
        self._cancelClick = nil
        if mouseBtn ~= "LeftButton" then return end
        local ok, valid = pcall(validTarget, self)
        if not ok or not valid then return cancelClick(self) end
        if self._onLeftClick then
            self._onLeftClick(self)
        else
            local s = ns.db.session
            completedCast = nil
            pendingCast = {
                item = self._target, expires = ns.Now() + 6, session = s, origin = ID.Origin(self._target),
            }
        end
    end)
    btn:SetScript("PostClick", function(self, mouseBtn)
        if self._cancelClick then self._cancelClick = nil; return end
        if mouseBtn == "RightButton" and not inCombat() then
            if self._onRightClick then
                self._onRightClick(self)
            else
                skipButtonTarget(self)
            end
        end
    end)
    return btn
end

function DE.ShowTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = queue[1]
    if not tip or not owner or not L or not C then return end
    local rightTag = (#queue > 0) and ((#queue == 1 and L.LOOT_COUNT_ONE) or L.LOOT_COUNT_FMT:format(#queue)) or nil
    local anchor = UI.TipAnchor(owner)
    tip:SetOwner(owner, anchor, 0, (anchor == "ANCHOR_BOTTOM") and -4 or 4)
    tip:ClearLines()
    UI.TipHeader(tip, L.DE_TIP_TITLE, C.arcane, rightTag, C.text2, DE.GetSpellIcon(), true)
    if inCombat() then
        tip:AddLine(L.TIP_COMBAT_LOCKED, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality)
        local itemLeft = UI.TipIcon(cand.icon or 134400, true) .. (cand.name or L.RULE_ITEM)
        local gainStr = (cand.gainPct and cand.gainPct > 0)
            and L.TIP_DE_GAIN_PCT:format(ns.FormatGold(cand.gain, true), cand.gainPct)
            or ("+" .. ns.FormatGold(cand.gain, true))
        UI.TipRow(tip, itemLeft, gainStr, { qr, qg, qb }, UI.MoneyColor(cand.gain, true))
        UI.TipRow(tip, L.TIP_DE_EXPECTED, ns.FormatGold(cand.deValue, true), C.text2, C.arcane)
        UI.TipRow(tip, L.TIP_DE_ALT, ns.FormatGold(cand.altValue, true), C.text2, C.text2)
        if #queue > 1 then
            UI.TipSpacer(tip)
            UI.TipRow(tip, L.TIP_DE_QUEUE_FMT:format(#queue), "+" .. ns.FormatGold(totalGain, true), C.text2, UI.MoneyColor(totalGain, true))
        end
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK, L.TIP_ACT_DISENCHANT)
        UI.TipHint(tip, L.TIP_KEY_SKIP_DE, L.TIP_ACT_SKIP)
    end
    tip:Show()
end

function DE.ShowSkipTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = queue[1]
    if not tip or not owner or not L or not C then return end
    local rightTag = (#queue > 0) and ((#queue == 1 and L.LOOT_COUNT_ONE) or L.LOOT_COUNT_FMT:format(#queue)) or nil
    local anchor = UI.TipAnchor(owner)
    tip:SetOwner(owner, anchor, 0, (anchor == "ANCHOR_BOTTOM") and -4 or 4)
    tip:ClearLines()
    UI.TipHeader(tip, L.DE_SKIP_TIP_TITLE, C.text2, rightTag, C.text2)
    if cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality)
        local itemLeft = UI.TipIcon(cand.icon or 134400, true) .. (cand.name or L.RULE_ITEM)
        local gainStr = (cand.gainPct and cand.gainPct > 0)
            and L.TIP_DE_GAIN_PCT:format(ns.FormatGold(cand.gain, true), cand.gainPct)
            or ("+" .. ns.FormatGold(cand.gain, true))
        UI.TipRow(tip, itemLeft, gainStr, { qr, qg, qb }, UI.MoneyColor(cand.gain, true))
    end
    tip:AddLine(L.DE_SKIP_TIP_BODY, C.text2[1], C.text2[2], C.text2[3], true)
    tip:Show()
end

function DE.AwaitingMaterial(s, key)
    local cast = currentCast(s)
    if not cast then return false end
    return not key or ns.Prices.IsDisenchantMaterial(cast.item, tonumber(key:match("^item:(%d+)")))
end

local function recordMaterial(cast)
    if not cast.link or cast ~= completedCast then return end
    completedCast = nil
    ns.VendorReceipts.FinishDisenchant(cast.vendor)
    ns.Tracker.AddLootedItem(cast.link, cast.id, cast.qty, {
        session = cast.session, zone = cast.origin.zone, run = cast.origin.run, disenchant = true,
    })
end

local function finishCast()
    local cast = pendingCast
    if not cast then return end
    if not currentCast(ns.db.session) then
        pendingCast = nil
    elseif cast.success and castTarget(cast) then
        pendingCast, completedCast = nil, cast
        cast.expires = ns.Now() + 3
        ns.Tracker.DecrementItem(cast.item.key, 1, cast.origin)
        recordMaterial(cast)
    elseif cast.drops and cast.success and cast.link and cast.otherGone then
        -- All three signals arrived without consuming a proven drop.
        -- Never match a later sale to the spellbook cast.
        ns.VendorReceipts.FinishDisenchant(cast.vendor)
        pendingCast = nil
    end
end

function DE.CaptureMaterial(s, link, id, qty)
    local cast = currentCast(s)
    if not cast or cast.link or not ns.Prices.IsDisenchantMaterial(cast.item, id) then return end
    cast.link, cast.id, cast.qty = link, id, qty
    if cast == pendingCast and cast.drops and cast.otherGone then finishCast()
    else recordMaterial(cast) end
    return true
end

ns.On("BAG_CONTEXT_CHANGED", function()
    -- A spellbook cast has no named target. Close its search before a
    -- vendor, trade or bank can make an unrelated drop disappear.
    if pendingCast and pendingCast.drops and ID.Blocked() then
        finishCast()
        pendingCast = nil
    end
    opt.skipVer = opt.skipVer + 1
end)
ns.On("PRICES_UPDATED", function()
    opt.pricesVer = opt.pricesVer + 1
    wipeTable(opt.liveQuoteAt)
    opt.lastLiveAt = nil
    DE.Scan()
end)
ns.On("SESSION_ITEMS_CHANGED", function(reason)
    opt.skipVer = opt.skipVer + 1
    if pendingCast and pendingCast.session ~= ns.db.session then pendingCast = nil end
    if completedCast and completedCast.session ~= ns.db.session then completedCast = nil end
    if not suppressScan and reason ~= "materials" then DE.Scan() end
end)
ns.On("LOGIN_DATA", function()
    DE.RefreshSpellCache()
    -- A quote can arrive after the loot message without a price callback.
    -- Refresh only matched equipment, not every item in the bags.
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", function() pendingCast, completedCast = nil, nil end)
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function() DE.Scan(true) end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        suppressScan = true
        if pendingCast and pendingCast.others and ID.IsSnapshotFresh() then
            local rows = ID.BagRows()
            for _, guid in ipairs(pendingCast.others) do
                if not rows[guid] then pendingCast.otherGone = true; break end
            end
        end
        finishCast()
        suppressScan = false
        -- The button is hidden in combat and checks its price again before a
        -- click, so a bag change mid-fight needs no fresh auction quotes.
        local combat = inCombat()
        if combat then opt.combatDirty = true end
        DE.Scan(false)
    end)
    ns.RegisterEvent("SPELLS_CHANGED", function()
        DE.RefreshSpellCache()
        DE.Scan()
    end)
    local function onSpell(event, unit, guid, spellID)
        local cast = pendingCast
        if not cast or cast.success or not ns.PlainStr(unit) or unit ~= "player"
            or not ns.PlainNum(spellID) or spellID ~= DISENCHANT_SPELL_ID
            or not ns.PlainStr(guid) or guid == "" or (cast.guid and cast.guid ~= guid) then return end
        if event == "UNIT_SPELLCAST_SENT" or event == "UNIT_SPELLCAST_START" then
            cast.guid = guid
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            cast.success = true
            finishCast()
        else
            pendingCast = nil
        end
    end
    ns.RegisterEvent("UNIT_SPELLCAST_SENT", function(event, unit, _, guid, spellID)
        local own = ns.PlainNum(spellID) and spellID == DISENCHANT_SPELL_ID and unit == "player"
            and ns.PlainStr(guid) and guid ~= ""
        -- Older gear never matches a drop, so its cast would stay open and
        -- hide the next one. A new cast means the previous one is over.
        if own and pendingCast and pendingCast.drops and pendingCast.success and pendingCast.guid ~= guid then
            finishCast()
            if pendingCast then pendingCast = nil end
        end
        if own and not currentCast(ns.db.session) then
            manualCast(guid)
        elseif pendingCast then
            onSpell(event, unit, guid, spellID)
        end
    end)
    ns.RegisterEvent("UNIT_SPELLCAST_START", onSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", onSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_FAILED", onSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_FAILED_QUIET", onSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", onSpell)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        local pending = deferredOverlays
        deferredOverlays = {}
        for btn, req in pairs(pending) do
            if req.visible then
                if req.spec then
                    DE.SyncSecureMacro(btn, req.slot, true, req.strata, req.spec)
                else
                    DE.SyncSecureOverlay(btn, req.slot, true, req.strata, req.label, req.valText, req.valCol, req.frameless, req.countText)
                end
            else
                DE.HideSecureOverlay(btn)
            end
        end
        if not ns.BagActions then DE.Scan(false) end
    end)
end)
