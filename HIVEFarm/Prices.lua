-- Prices.lua: ordered WoW Forever price-source cascade (TSM 4.15+, Auctionator v1, NaowhForever, Goldwright, AHDB/AuctionDB, Auctioneer, auxForever/Aux, BootyBayBroker, Vendor).
-- Never uses KiwiFarm-style max() inflation; protects BoP items from AH pricing; pcall-guards all foreign APIs.
local _, ns = ...

local Prices = {}
ns.Prices = Prices

local floor, ceil, max = math.floor, math.ceil, math.max
local type, tostring, tonumber, pairs, ipairs, next = type, tostring, tonumber, pairs, ipairs, next

local CALLER_ID = "HIVEFarm"
Prices.DEMONIC_RUNE_ID = 12662
Prices.DARK_RUNE_ID = 20520
local DEFAULT_PRIORITY = ns.PricePriority
local Broker = ns.BootyBay
-- Each profession has a bounded FIFO of exact links. An auction scan may
-- see many variants of the same item, each with a different price.
local QUOTE_LIMIT = 512
local function newCache()
    return { quotes = {}, keys = {}, cursor = 1 }
end
local cache, otherProfession = newCache(), newCache()

local function storeQuote(bucket, key, quote)
    local quotes = bucket.quotes
    if quotes[key] == nil then
        local slot = bucket.cursor
        local old = bucket.keys[slot]
        if old then quotes[old] = nil end
        bucket.keys[slot] = key
        bucket.cursor = slot == QUOTE_LIMIT and 1 or slot + 1
    end
    quotes[key] = quote
end
local priceRevision = 0
local evtState = { depth = 0, scope = nil }
local atrRegistered = false
local naowhHooked = false
local naowhRefreshPending = false
local goldwrightRegistered = false
local goldwrightRefreshPending = false
local ahdbRegistered = false
local ahdbRefreshPending = false

local function safeNum(v)
    if ns.PlainNum(v) and v > 0 then
        return floor(v + 0.5)
    end
    return nil
end

local function auctionatorAPI()
    local api = type(Auctionator) == "table" and Auctionator.API
    return type(api) == "table" and type(api.v1) == "table" and api.v1 or nil
end

function Prices.IsAvailable(key)
    if key == "bbb" then return Broker.Available() end
    if key == "vendor" then return true end
    if key == "tsm" then
        return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
    elseif key == "auctionator" then
        if type(Auctionator) == "table" and type(Auctionator.API) == "table"
            and type(Auctionator.API.v1) == "table"
            and type(Auctionator.API.v1.GetAuctionPriceByItemLink) == "function" then
            return true
        end
        return type(Atr_GetAuctionPrice) == "function"
    elseif key == "naowh" then
        return type(NaowhForever) == "table" and type(NaowhForever.AuctionPrice) == "function"
    elseif key == "goldwright" then
        local gw = _G.GoldwrightAPI
        if type(gw) ~= "table" or type(gw.GetPrice) ~= "function" then return false end
        if type(gw.IsReady) == "function" then
            local ok, ready = pcall(gw.IsReady)
            return ok and ready == true
        end
        return true
    elseif key == "ahdb" then
        local adb = _G.AuctionDB
        if type(adb) ~= "table" then return false end
        if type(adb.LastPrice) == "function" then
            if type(adb.SavedHouse) == "function" then
                return type(adb.sv) == "table" and type(adb.sv.houses) == "table"
            end
            return true
        end
        return type(adb.AHGetAuctionInfoByLink) == "function"
    elseif key == "auctioneer" then
        return type(AucAdvanced) == "table" and type(AucAdvanced.API) == "table"
            and type(AucAdvanced.API.GetMarketValue) == "function"
    elseif key == "aux" then
        local api = _G.AuxForeverAPI
        if type(api) == "table"
            and (type(api.GetLatestPrice) == "function" or type(api.GetUsualPrice) == "function") then
            if type(api.IsReady) == "function" then
                local ok, ready = pcall(api.IsReady)
                if ok and ready == true then return true end
            else
                return true
            end
        end
        if type(aux) ~= "table" then return false end
        local hist = (type(aux.core) == "table" and aux.core.history) or aux.history
        return type(hist) == "table" and (type(hist.market_value) == "function" or type(hist.value) == "function")
    end
    return false
end

-- These providers can be loaded without prices yet: fresh from the first scan, or still reading their data. They stay in
-- the list meanwhile, where they can be sorted and switched off.
local READY_LATER = { goldwright = "GoldwrightAPI", ahdb = "AuctionDB", aux = "AuxForeverAPI" }
function Prices.IsInstalled(key)
    if key == "bbb" then return Broker.Present() end
    return Prices.IsAvailable(key) or READY_LATER[key] ~= nil and type(_G[READY_LATER[key]]) == "table"
end

function Prices.InvalidateCache()
    if cache.keys[1] then cache = newCache() end
    if otherProfession.keys[1] then otherProfession = newCache() end
    priceRevision = priceRevision + 1
    if evtState.scope then evtState.scope = { revision = priceRevision } end
end

ns.On("SESSION_RELEASED", Prices.InvalidateCache)

function Prices.PriceRevision()
    return priceRevision
end

function Prices.BeginEventScope()
    evtState.depth = evtState.depth + 1
    if evtState.depth == 1 then
        evtState.scope = { revision = priceRevision }
    end
end

function Prices.EndEventScope()
    if evtState.depth > 0 then
        evtState.depth = evtState.depth - 1
        if evtState.depth == 0 then
            evtState.scope = nil
        end
    end
end

-- Keep these tables on the caller's stack. Even if a scan is interrupted,
-- no subsequent click or nested scan can inherit its prices.
local function resetScopeIfStale(scope)
    if scope.revision ~= priceRevision then
        scope.revision = priceRevision
        scope.auctionator, scope.goldwright, scope.materials = nil, nil, nil
        scope.meta, scope.avail, scope.tsmSrc, scope.ahdbHouse, scope.auxReady, scope.now = nil, nil, nil, nil, nil, nil
    end
end

local function scanCache(scan, source)
    if not scan then return end
    resetScopeIfStale(scan)
    if not scan[source] then scan[source] = {} end
    return scan[source]
end

local function isAvailableScoped(key, scope)
    if scope then
        resetScopeIfStale(scope)
        local av = scope.avail
        if av and av[key] ~= nil then return av[key] end
        local res = Prices.IsAvailable(key)
        if not av then av = {}; scope.avail = av end
        av[key] = res
        return res
    end
    return Prices.IsAvailable(key)
end

local function scopeNow(scope)
    if scope then
        resetScopeIfStale(scope)
        if not scope.now then scope.now = ns.Now() end
        return scope.now
    end
    return ns.Now()
end

local function registerAuctionatorCallback()
    if atrRegistered then return end
    if type(Auctionator) == "table" and type(Auctionator.API) == "table"
        and type(Auctionator.API.v1) == "table"
        and type(Auctionator.API.v1.RegisterForDBUpdate) == "function" then
        local ok = pcall(Auctionator.API.v1.RegisterForDBUpdate, CALLER_ID, function()
            Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
        if ok then atrRegistered = true end
    end
end

local function registerNaowhCallback()
    if naowhHooked then return end
    if type(hooksecurefunc) == "function" and type(NaowhForever) == "table"
        and type(NaowhForever.AuctionPricesChanged) == "function" then
        local ok = pcall(hooksecurefunc, NaowhForever, "AuctionPricesChanged", function()
            if naowhRefreshPending then return end
            naowhRefreshPending = true
            local function run()
                naowhRefreshPending = false
                pcall(function()
                    Prices.InvalidateCache()
                    ns.Emit("PRICES_UPDATED")
                end)
            end
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.3, run)
            else
                run()
            end
        end)
        if ok then naowhHooked = true end
    end
end

local function scheduleGoldwrightRefresh()
    if goldwrightRefreshPending then return end
    goldwrightRefreshPending = true
    local function run()
        goldwrightRefreshPending = false
        pcall(function()
            Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0.3, run)
    else
        run()
    end
end

local function registerGoldwrightCallback()
    if goldwrightRegistered then return end
    local gw = _G.GoldwrightAPI
    if type(gw) == "table" and type(gw.RegisterCallback) == "function" then
        local ok1 = pcall(gw.RegisterCallback, "READY", scheduleGoldwrightRefresh)
        local ok2 = pcall(gw.RegisterCallback, "PRICES_CHANGED", scheduleGoldwrightRefresh)
        if ok1 or ok2 then goldwrightRegistered = true end
    end
end

local function scheduleAHDBRefresh()
    if ahdbRefreshPending then return end
    ahdbRefreshPending = true
    local function run()
        ahdbRefreshPending = false
        pcall(function()
            Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0.3, run)
    else
        run()
    end
end

local function registerAHDBCallback()
    if ahdbRegistered then return end
    local adb = _G.AuctionDB
    if type(adb) == "table" and type(adb.Listen) == "function" then
        local events = { "LOGIN", "SCAN_DATA", "SCAN_LINKS", "SCAN_TOTALS", "HISTORY_MERGED" }
        local registered = false
        for i = 1, #events do
            local ok = pcall(adb.Listen, adb, events[i], scheduleAHDBRefresh)
            if ok then registered = true end
        end
        if registered then ahdbRegistered = true end
    end
end

function Prices.OnAddonLoaded(addonName)
    if addonName == "BootyBayBroker" then
        if ns.loggedIn then Broker.Connect(true) end
        return
    end
    if addonName == "Auctionator" then
        registerAuctionatorCallback()
    elseif addonName == "NaowhForever" or addonName == "NaowhForever_QoL"
        or addonName == "NaowhForever_Market" or addonName == "NaowhForever_AuctionData" then
        registerNaowhCallback()
    elseif addonName == "Goldwright" then
        registerGoldwrightCallback()
    elseif addonName == "AuctionDB" then
        registerAHDBCallback()
    end
    if addonName == "TradeSkillMaster" or addonName == "Auctionator"
        or addonName == "NaowhForever" or addonName == "NaowhForever_QoL"
        or addonName == "NaowhForever_Market" or addonName == "NaowhForever_AuctionData"
        or addonName == "Goldwright" or addonName == "AuctionDB"
        or addonName == "Auc-Advanced"
        or addonName == "auxForever" or addonName == "auxForever_AppData"
        or addonName == "aux-addon" then
        Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end
end

local function resolveItemID(itemLink, itemID)
    if ns.PlainNum(itemID) and itemID > 0 then
        return math.floor(itemID)
    end
    if ns.PlainStr(itemLink) then
        local id = tonumber(itemLink:match("item:(%d+)"))
        if id and id > 0 then return id end
    end
    return nil
end

local MAX_CUSTOM_COPPER = 9999999999 -- 999,999g 99s 99c

function Prices.ParseMoney(raw)
    if ns.PlainNum(raw) then
        if raw < 0 or raw > MAX_CUSTOM_COPPER then return nil end
        return math.floor(raw + 0.5)
    end
    if not ns.PlainStr(raw) then return nil end
    local s = raw:match("^%s*(.-)%s*$"):lower()
    if s == "" then return nil end
    local plain = s:gsub(",", ".")
    if plain:match("^%d+%.?%d*$") or plain:match("^%.%d+$") then
        local n = tonumber(plain)
        if not n or n < 0 then return nil end
        local c = math.floor(n * 10000 + 0.5)
        if c < 0 or c > MAX_CUSTOM_COPPER then return nil end
        return c
    end
    local pos, len, total = 1, #plain, 0
    local seenG, seenS, seenC, seenK, found = false, false, false, false, false
    while pos <= len do
        pos = plain:match("^%s*()", pos)
        if pos > len then break end
        if seenK then return nil end
        local numStr, unit, nextPos = plain:match("^(%d+%.?%d*)%s*([gsck])()", pos)
        if not numStr then
            numStr, unit, nextPos = plain:match("^(%.%d+)%s*([gsck])()", pos)
        end
        if not numStr then return nil end
        local n = tonumber(numStr)
        if not n or n < 0 then return nil end
        if unit == "g" then
            if seenG then return nil end
            seenG = true
            total = total + n * 10000
        elseif unit == "s" then
            if seenS then return nil end
            seenS = true
            total = total + n * 100
        elseif unit == "k" and not seenG and not seenS and not seenC then
            -- Standalone "1k" / "1.5k" means thousands of gold, matching WoW/TSM notation.
            seenK = true
            total = total + n * 1000 * 10000
        else
            -- Copper ("c", or German "k" after g/s like "1g 25s 50k") must be a whole number.
            if seenC or numStr:find(".", 1, true) then return nil end
            seenC = true
            total = total + n
        end
        found = true
        pos = nextPos
    end
    if not found then return nil end
    local c = math.floor(total + 0.5)
    if c < 0 or c > MAX_CUSTOM_COPPER then return nil end
    return c
end

function Prices.FormatInputMoney(copper)
    if not ns.PlainNum(copper) or copper <= 0 then return "0" end
    local c = math.floor(copper + 0.5)
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local k = c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if k > 0 then parts[#parts + 1] = k .. "c" end
    return #parts > 0 and table.concat(parts, " ") or "0"
end

-- Old numeric rules cover only the ordinary, suffix-free item. A random
-- enchantment needs an explicit rule for this exact variant.
local function overrideKey(id, key)
    if not key or key == "item:" .. id .. ":0" then return id end
    if type(key) ~= "string" then return end
    local owner, bonus = key:match("^item:(%d+):%-?%d+(.*)$")
    if tonumber(owner) == id and (bonus == "" or bonus:match("^:b%d[%d.]*$")) then return key end
end

local function ruleVariant(key)
    local s = ns.db and ns.db.session
    local entry = key and s and s.items and s.items[key]
    return entry and entry.variantKey or key
end

local function revokePendingVendor(id, rule)
    if not ns.db or type(ns.db.pendingVendor) ~= "table" then return end
    for _, saved in pairs(ns.db.pendingVendor) do
        if type(saved) == "table" then
            for guid, record in pairs(saved) do
                if type(record) == "table" and record.id == id and overrideKey(id, record.key) == rule then
                    -- Withdrawing a sale must not release the partner for disenchanting.
                    if ns.Tracker.IsCombineInput(id) then record.pairOnly = true
                    else saved[guid] = nil end
                end
            end
        end
    end
end

local function ruleItemID(rk)
    if ns.PlainNum(rk) and rk > 0 then return math.floor(rk) end
    if type(rk) == "string" then
        local id = tonumber(rk:match("^item:(%d+)"))
        if id and id > 0 then return id end
    end
    return nil
end

local function resolveRuleKey(id, key, overrides, rules)
    local hasVnd = type(overrides) == "table" and next(overrides) ~= nil
    local hasRule = type(rules) == "table" and next(rules) ~= nil
    if not hasVnd and not hasRule then return nil, false, false end
    local vkey = key ~= nil and ruleVariant(key) or nil
    local maybeID = (hasVnd and overrides[id] == true) or (hasRule and rules[id] ~= nil)
    local maybeKey = vkey ~= nil and ((hasVnd and overrides[vkey] == true) or (hasRule and rules[vkey] ~= nil))
    if not maybeID and not maybeKey then return nil, false, false end
    return overrideKey(id, vkey), hasVnd, hasRule
end

local function getItemRuleFields(itemID, key)
    local prices = ns.db and ns.db.prices
    if type(prices) ~= "table" then return nil end
    local id = ns.PlainNum(itemID) and floor(itemID) or nil
    if not id or id <= 0 then return nil end
    local overrides = prices.vendorOverrides
    local rules = prices.itemRules
    local rk, hasVnd, hasRule = resolveRuleKey(id, key, overrides, rules)
    if not rk then return nil end
    if hasVnd and overrides[rk] == true then
        return "vendor", true, nil, rk, nil
    end
    local rec = hasRule and rules[rk]
    if type(rec) == "table" and (rec.mode == "market" or rec.mode == "vendor" or rec.mode == "custom") then
        return rec.mode, false, rec.mode == "custom" and (rec.copper or 0) or nil, rk, rec
    end
    return nil
end

function Prices.IsVendorOverride(itemID, key)
    local overrides = ns.db and ns.db.prices and ns.db.prices.vendorOverrides
    if type(overrides) ~= "table" or not next(overrides) then
        return false
    end
    local id = ns.PlainNum(itemID) and floor(itemID) or nil
    if not id or id <= 0 then return false end
    key = key ~= nil and ruleVariant(key) or nil
    if overrides[id] ~= true and (not key or overrides[key] ~= true) then
        return false
    end
    local rk = overrideKey(id, key)
    return rk ~= nil and overrides[rk] == true
end

function Prices.GetItemRule(itemID, key)
    local mode, sell, copper, rk, rec = getItemRuleFields(itemID, key)
    if not mode then return nil end
    if sell then
        local prices = ns.db.prices
        local meta = type(prices.itemRuleMeta) == "table" and prices.itemRuleMeta[rk] or nil
        return {
            mode = "vendor",
            sell = true,
            ruleKey = rk,
            name = meta and meta.name or nil,
            link = meta and meta.link or nil,
            quality = meta and meta.quality or nil,
            icon = meta and meta.icon or nil,
        }
    end
    return {
        mode = mode,
        sell = false,
        copper = copper,
        ruleKey = rk,
        name = rec.name,
        link = rec.link,
        quality = rec.quality,
        icon = rec.icon,
    }
end

-- Rows in the open session need only these values, not a copy of the
-- rule with its icon, name and item link on every refresh.
function Prices.EntryRuleFields(entry)
    if entry and not entry.ambiguousVariant then
        return getItemRuleFields(entry.id, entry.key)
    end
end

function Prices.GetEntryRule(entry)
    if not entry or entry.ambiguousVariant then return nil end
    return Prices.GetItemRule(entry.id, entry.key)
end

function Prices.IsVendorValued(itemID, key)
    local mode = getItemRuleFields(itemID, key)
    return mode == "vendor"
end

function Prices.IsDemonicRuneProxy(itemID)
    return itemID == Prices.DEMONIC_RUNE_ID
        and ns.db ~= nil and ns.db.prices ~= nil and ns.db.prices.demonicRuneAsDarkRune == true
end

-- A base-item key alone cannot tell an incomplete loot row from a
-- fully identified copy in the bag. Only the latter can use the rule.
function Prices.HasEntryRule(entry)
    return entry and not entry.ambiguousVariant and Prices.IsVendorOverride(entry.id, entry.key)
end

local function storeRuleMeta(rk, meta)
    if not meta then return end
    if type(ns.db.prices.itemRuleMeta) ~= "table" then ns.db.prices.itemRuleMeta = {} end
    ns.db.prices.itemRuleMeta[rk] = {
        name = ns.PlainStr(meta.name) and meta.name or nil,
        link = ns.PlainStr(meta.link) and meta.link or nil,
        quality = ns.PlainNum(meta.quality) and meta.quality or nil,
        icon = ns.Plain(meta.icon) and meta.icon or nil,
    }
end

function Prices.CanUseMarketRule(meta)
    if not meta then return true end
    return meta.bindType ~= 1 and meta.bindType ~= 4
end

function Prices.CanUseSellRule(meta, itemID)
    if not meta then return true end
    local id = itemID or meta.id
    local combineRes = ns.Tracker and ns.Tracker.IsCombineResult and ns.Tracker.IsCombineResult(id)
    return (meta.sellPrice or 0) > 0
        and (meta.quality or 1) >= 0 and ((meta.quality or 1) < 4 or combineRes)
        and meta.bindType ~= 4 and meta.classID ~= 12
end

-- A lookup by link can fall back to the base item before the exact
-- suffix is available. Keep the saved label and link in that case.
function Prices.RuleDisplayMeta(meta, id, key)
    if type(key) == "number" then key = "item:" .. id .. ":0" end
    if meta and ns.Tracker.ItemKey(meta.link, id) == key then return meta end
end

function Prices.SetItemRule(itemID, key, mode, copper, sell, meta)
    if not ns.db then ns.InitDB() end
    local id = ns.PlainNum(itemID) and math.floor(itemID) or nil
    if not id or id <= 0 then return false, "invalid" end
    if type(ns.db.prices.vendorOverrides) ~= "table" then ns.db.prices.vendorOverrides = {} end
    if type(ns.db.prices.itemRules) ~= "table" then ns.db.prices.itemRules = {} end
    if type(ns.db.prices.itemRuleMeta) ~= "table" then ns.db.prices.itemRuleMeta = {} end
    local rk = overrideKey(id, ruleVariant(key))
    if not rk then return false, "invalid" end

    if not mode or mode == "auto" then
        local hadSell = ns.db.prices.vendorOverrides[rk] == true
        ns.db.prices.vendorOverrides[rk] = nil
        ns.db.prices.itemRules[rk] = nil
        ns.db.prices.itemRuleMeta[rk] = nil
        if hadSell then revokePendingVendor(id, rk) end
        Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
        return true
    end

    if mode ~= "market" and mode ~= "vendor" and mode ~= "custom" then
        return false, "invalid"
    end

    local cleanCopper
    if mode == "custom" then
        local c = tonumber(copper)
        if not ns.PlainNum(c) or c < 0 or c > MAX_CUSTOM_COPPER then
            return false, "invalid"
        end
        cleanCopper = math.floor(c + 0.5)
    end

    local metaLink = meta and ns.PlainStr(meta.link) and meta.link or nil
    local live = Prices.GetItemMeta and Prices.GetItemMeta(metaLink, id) or nil
    local classID = live and live.classID or nil
    if not classID then
        local instFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if type(instFn) == "function" then
            local okI, _, _, _, _, _, instClassID = pcall(instFn, metaLink or id)
            if okI and ns.PlainNum(instClassID) then classID = instClassID end
        end
    end
    if (classID == 2 or classID == 4) and metaLink
        and ns.Tracker and ns.Tracker.HasGearVariant and not ns.Tracker.HasGearVariant(metaLink) then
        return false, "ambiguous"
    end
    if mode == "market" or (mode == "vendor" and sell == true) then
        if not live or not live.saleDataReady then
            if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
                pcall(C_Item.RequestLoadItemDataByID, id)
            end
            return false, "loading"
        end
        if mode == "market" and not Prices.CanUseMarketRule(live) then
            return false, "bound"
        end
        if mode == "vendor" and sell == true and not Prices.CanUseSellRule(live, id) then
            return false, "unsellable"
        end
    end

    local display = Prices.RuleDisplayMeta(live, id, rk)
        or ns.db.prices.itemRules[rk] or ns.db.prices.itemRuleMeta[rk]
    local resolvedMeta = {
        name = (meta and ns.PlainStr(meta.name) and meta.name) or (display and display.name) or nil,
        link = metaLink or (display and display.link),
        quality = (meta and ns.PlainNum(meta.quality) and meta.quality) or (display and display.quality) or nil,
        icon = (meta and ns.Plain(meta.icon) and meta.icon) or (display and display.icon) or nil,
    }

    if mode == "vendor" and sell == true then
        ns.db.prices.vendorOverrides[rk] = true
        ns.db.prices.itemRules[rk] = nil
        storeRuleMeta(rk, resolvedMeta)
        Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
        return true
    end

    local hadSell = ns.db.prices.vendorOverrides[rk] == true
    ns.db.prices.vendorOverrides[rk] = nil
    ns.db.prices.itemRuleMeta[rk] = nil
    if hadSell then revokePendingVendor(id, rk) end

    if mode == "market" or mode == "vendor" then
        ns.db.prices.itemRules[rk] = {
            mode = mode,
            name = resolvedMeta.name,
            link = resolvedMeta.link,
            quality = resolvedMeta.quality,
            icon = resolvedMeta.icon,
        }
    else
        ns.db.prices.itemRules[rk] = {
            mode = "custom",
            copper = cleanCopper,
            name = resolvedMeta.name,
            link = resolvedMeta.link,
            quality = resolvedMeta.quality,
            icon = resolvedMeta.icon,
        }
    end

    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    return true
end

function Prices.ClearAllItemRules()
    if not ns.db or type(ns.db.prices) ~= "table" then return 0 end
    local removed = 0
    if type(ns.db.prices.vendorOverrides) == "table" then
        for rk, v in pairs(ns.db.prices.vendorOverrides) do
            if v == true then
                local id = ruleItemID(rk)
                if id then revokePendingVendor(id, rk) end
                removed = removed + 1
            end
            ns.db.prices.vendorOverrides[rk] = nil
        end
    end
    if type(ns.db.prices.itemRules) == "table" then
        for rk in pairs(ns.db.prices.itemRules) do
            ns.db.prices.itemRules[rk] = nil
            removed = removed + 1
        end
    end
    if type(ns.db.prices.itemRuleMeta) == "table" then
        for rk in pairs(ns.db.prices.itemRuleMeta) do
            ns.db.prices.itemRuleMeta[rk] = nil
        end
    end
    if removed > 0 then
        Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end
    return removed
end

function Prices.ClearItemRuleByKey(rk)
    if not ns.db or rk == nil then return false end
    local id = ruleItemID(rk)
    local hadSell = ns.db.prices.vendorOverrides and ns.db.prices.vendorOverrides[rk] == true
    if ns.db.prices.vendorOverrides then ns.db.prices.vendorOverrides[rk] = nil end
    if ns.db.prices.itemRules then ns.db.prices.itemRules[rk] = nil end
    if ns.db.prices.itemRuleMeta then ns.db.prices.itemRuleMeta[rk] = nil end
    if hadSell and id then revokePendingVendor(id, rk) end
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    return true
end

function Prices.RestoreItemRule(rec)
    if not ns.db or type(rec) ~= "table" or rec.ruleKey == nil then return false end
    local rk = rec.ruleKey
    if type(ns.db.prices.vendorOverrides) ~= "table" then ns.db.prices.vendorOverrides = {} end
    if type(ns.db.prices.itemRules) ~= "table" then ns.db.prices.itemRules = {} end
    if type(ns.db.prices.itemRuleMeta) ~= "table" then ns.db.prices.itemRuleMeta = {} end
    local meta = { name = rec.name, link = rec.link, quality = rec.quality, icon = rec.icon }
    if rec.mode == "vendor" and rec.sell == true then
        ns.db.prices.vendorOverrides[rk] = true
        ns.db.prices.itemRules[rk] = nil
        storeRuleMeta(rk, meta)
    elseif rec.mode == "market" or rec.mode == "vendor" or rec.mode == "custom" then
        ns.db.prices.vendorOverrides[rk] = nil
        ns.db.prices.itemRules[rk] = {
            mode = rec.mode,
            copper = rec.mode == "custom" and (rec.copper or 0) or nil,
            name = meta.name,
            link = meta.link,
            quality = meta.quality,
            icon = meta.icon,
        }
        ns.db.prices.itemRuleMeta[rk] = nil
    else
        return false
    end
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    return true
end

function Prices.HasItemRules()
    local prices = ns.db and ns.db.prices
    return type(prices) == "table" and (
        (type(prices.vendorOverrides) == "table" and next(prices.vendorOverrides) ~= nil)
        or (type(prices.itemRules) == "table" and next(prices.itemRules) ~= nil))
end

function Prices.CountItemRules()
    if not Prices.HasItemRules() then return 0 end
    local prices = ns.db.prices
    local seen, count = {}, 0
    if type(prices.vendorOverrides) == "table" then
        for rk, v in pairs(prices.vendorOverrides) do
            if v == true and not seen[rk] then
                seen[rk] = true
                count = count + 1
            end
        end
    end
    if type(prices.itemRules) == "table" then
        for rk, rec in pairs(prices.itemRules) do
            if type(rec) == "table" and not seen[rk] then
                seen[rk] = true
                count = count + 1
            end
        end
    end
    return count
end

function Prices.ListItemRules()
    local prices = ns.db and ns.db.prices
    if type(prices) ~= "table" then return {} end
    local seen, out = {}, {}
    local function push(rk, mode, sell, copper, savedMeta)
        if seen[rk] then return end
        local id = ruleItemID(rk)
        if not id then return end
        seen[rk] = true
        local key = type(rk) == "string" and rk or ("item:" .. id .. ":0")
        local link = savedMeta and savedMeta.link or nil
        local live = Prices.RuleDisplayMeta(Prices.GetItemMeta(link, id), id, key)
        local name = (live and live.name) or (savedMeta and savedMeta.name) or ("Item #" .. tostring(id))
        local quality = (live and live.quality) or (savedMeta and savedMeta.quality) or 1
        local icon = (live and live.icon) or (savedMeta and savedMeta.icon) or 134400
        local fullLink = link or (live and live.link)
        out[#out + 1] = {
            ruleKey = rk,
            id = id,
            key = key,
            mode = mode,
            sell = sell and true or false,
            copper = copper,
            name = name,
            link = fullLink,
            quality = quality,
            icon = icon,
            sellPrice = live and live.sellPrice or nil,
        }
    end
    if type(prices.vendorOverrides) == "table" then
        for rk, v in pairs(prices.vendorOverrides) do
            if v == true then
                local meta = type(prices.itemRuleMeta) == "table" and prices.itemRuleMeta[rk] or nil
                push(rk, "vendor", true, nil, meta)
            end
        end
    end
    if type(prices.itemRules) == "table" then
        for rk, rec in pairs(prices.itemRules) do
            if type(rec) == "table" and (rec.mode == "market" or rec.mode == "vendor" or rec.mode == "custom") then
                push(rk, rec.mode, false, rec.mode == "custom" and (rec.copper or 0) or nil, rec)
            end
        end
    end
    table.sort(out, function(a, b)
        local na, nb = (a.name or ""):lower(), (b.name or ""):lower()
        if na ~= nb then return na < nb end
        return tostring(a.ruleKey) < tostring(b.ruleKey)
    end)
    return out
end

function Prices.ToggleVendorOverride(itemID, key, meta)
    if not ns.db then ns.InitDB() end
    local id = ns.PlainNum(itemID) and math.floor(itemID) or nil
    if not id or id <= 0 then return false end
    if type(ns.db.prices.vendorOverrides) ~= "table" then
        ns.db.prices.vendorOverrides = {}
    end
    if type(ns.db.prices.itemRules) ~= "table" then
        ns.db.prices.itemRules = {}
    end
    local rule = overrideKey(id, ruleVariant(key))
    if not rule then return false end
    local hadSell = ns.db.prices.vendorOverrides[rule] == true
    local metaLink = meta and ns.PlainStr(meta.link) and meta.link or nil
    local live = Prices.GetItemMeta and Prices.GetItemMeta(metaLink, id) or nil
    if not hadSell then
        local classID = live and live.classID or nil
        if not classID then
            local instFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
            if type(instFn) == "function" then
                local okI, _, _, _, _, _, instClassID = pcall(instFn, metaLink or id)
                if okI and ns.PlainNum(instClassID) then classID = instClassID end
            end
        end
        if (classID == 2 or classID == 4) and metaLink
            and ns.Tracker and ns.Tracker.HasGearVariant and not ns.Tracker.HasGearVariant(metaLink) then
            return false, "ambiguous"
        end
        if not live or not live.saleDataReady then
            if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
                pcall(C_Item.RequestLoadItemDataByID, id)
            end
            return false, "loading"
        end
    end
    if not hadSell and live and not Prices.CanUseSellRule(live, id) then
        -- Unsellable items (Epics, 0c clams, quest items) clamp cleanly to a
        -- valuation-only vendor toggle instead of creating a dead Sale rule.
        local cur = ns.db.prices.itemRules[rule]
        if cur and cur.mode == "vendor" then
            ns.db.prices.itemRules[rule] = nil
            Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
            return false
        end
        return Prices.SetItemRule(id, key, "vendor", nil, false, meta)
    end
    local on = not hadSell
    ns.db.prices.vendorOverrides[rule] = on and true or nil
    if on then
        ns.db.prices.itemRules[rule] = nil
    elseif ns.db.prices.itemRules[rule] and ns.db.prices.itemRules[rule].mode == "vendor" then
        ns.db.prices.itemRules[rule] = nil
    end
    if on then
        local resolved = meta or Prices.RuleDisplayMeta(live, id, rule)
        storeRuleMeta(rule, resolved)
    else
        if type(ns.db.prices.itemRuleMeta) == "table" then
            ns.db.prices.itemRuleMeta[rule] = nil
        end
        -- A revoked instruction must also stop queued sales from previous sessions.
        revokePendingVendor(id, rule)
    end
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    return on
end

local function getItemInfoSafe(itemLink, itemID, scope)
    local active = scope or evtState.scope
    local mkey = itemLink or itemID
    local metaTbl
    if active and mkey ~= nil then
        resetScopeIfStale(active)
        metaTbl = active.meta
        if metaTbl then
            local cached = metaTbl[mkey]
            if cached then return cached end
        end
    end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, name, link, quality, ilvl, minLevel, _, _, _, _, icon, sellPrice, classID, subClassID, bindType = pcall(fn, itemLink or itemID)
    if (not ok or not ns.PlainStr(name)) and itemLink and ns.PlainNum(itemID) and itemID > 0 then
        ok, name, link, quality, ilvl, minLevel, _, _, _, _, icon, sellPrice, classID, subClassID, bindType = pcall(fn, itemID)
    end
    if not ok or not ns.PlainStr(name) then
        local reqID = resolveItemID(itemLink, itemID)
        if reqID and C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, reqID)
        end
        return nil
    end
    local itemLevel = (ns.PlainNum(ilvl) and ilvl > 0) and floor(ilvl) or nil
    if not itemLevel then
        local detFn = (C_Item and C_Item.GetDetailedItemLevelInfo) or _G.GetDetailedItemLevelInfo
        if type(detFn) == "function" then
            local okD, detIlvl = pcall(detFn, itemLink or itemID)
            if okD and ns.PlainNum(detIlvl) and detIlvl > 0 then
                itemLevel = floor(detIlvl)
            end
        end
    end
    local cid = ns.PlainNum(classID) and classID or nil
    local scid = ns.PlainNum(subClassID) and subClassID or nil
    if not cid or scid == nil then
        local instFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if type(instFn) == "function" then
            local okI, _, _, _, _, _, instClassID, instSubClassID = pcall(instFn, itemLink or itemID)
            if okI then
                if not cid and ns.PlainNum(instClassID) then cid = instClassID end
                if scid == nil and ns.PlainNum(instSubClassID) then scid = instSubClassID end
            end
        end
    end
    local qNum = ns.PlainNum(quality)
    local res = {
        name = name,
        link = ns.PlainStr(link) and link or itemLink,
        quality = qNum and quality or 1,
        itemLevel = itemLevel,
        minLevel = (ns.PlainNum(minLevel) and minLevel > 0) and floor(minLevel) or 0,
        icon = ns.Plain(icon) and icon or nil,
        sellPrice = safeNum(sellPrice) or 0,
        vendorKnown = ns.PlainNum(sellPrice) and sellPrice >= 0 and sellPrice == floor(sellPrice),
        saleDataReady = qNum and quality >= 0 and ns.PlainNum(bindType) and cid ~= nil
            and ns.PlainNum(sellPrice) and sellPrice >= 0,
        classID = cid,
        subClassID = scid,
        bindType = ns.PlainNum(bindType) and bindType or 0,
    }
    if active and mkey ~= nil then
        if not metaTbl then metaTbl = {}; active.meta = metaTbl end
        metaTbl[mkey] = res
    end
    return res
end
Prices.GetItemMeta = getItemInfoSafe

function Prices.IsTSMSourceValid(tsmSource)
    if not Prices.IsAvailable("tsm") then return false end
    local src = (ns.PlainStr(tsmSource) and tsmSource ~= "") and tsmSource or "DBMinBuyout"
    if type(TSM_API.IsCustomPriceValid) ~= "function" then return true end
    local ok, valid = pcall(TSM_API.IsCustomPriceValid, src)
    return ok and not ns.IsSecret(valid) and valid == true
end

local function queryTSM(itemLink, itemID, tsmSource, scope)
    local tsm = TSM_API
    if type(tsm) ~= "table" or type(tsm.GetCustomPriceValue) ~= "function" then return nil end
    local itemStr
    if type(tsm.ToItemString) == "function" and itemLink then
        local ok, s = pcall(tsm.ToItemString, itemLink)
        if ok and ns.PlainStr(s) then itemStr = s end
    end
    if not itemStr and itemID then
        itemStr = "i:" .. itemID
    end
    if not itemStr then return nil end

    local rawSrc = (ns.PlainStr(tsmSource) and tsmSource ~= "") and tsmSource or "DBMinBuyout"
    local src = rawSrc
    if type(tsm.IsCustomPriceValid) == "function" then
        local cachedSrc
        if scope then
            resetScopeIfStale(scope)
            cachedSrc = scope.tsmSrc and scope.tsmSrc[rawSrc]
        end
        if cachedSrc ~= nil then
            if cachedSrc == false then return nil end
            src = cachedSrc
        else
            local okV, valid = pcall(tsm.IsCustomPriceValid, rawSrc)
            if okV and not ns.IsSecret(valid) and not valid then
                -- Never silently swap an explicit external AHDBMinBuyout choice for DBMinBuyout/DBMarket;
                -- let the priority cascade fall through to direct AHDB or the next enabled source.
                if rawSrc == "AHDBMinBuyout" then
                    if scope then
                        if not scope.tsmSrc then scope.tsmSrc = {} end
                        scope.tsmSrc[rawSrc] = false
                    end
                    return nil
                end
                src = "DBMinBuyout"
            end
            if scope then
                if not scope.tsmSrc then scope.tsmSrc = {} end
                scope.tsmSrc[rawSrc] = src
            end
        end
    end
    local ok, val = pcall(tsm.GetCustomPriceValue, src, itemStr)
    local price = ok and safeNum(val) or nil
    if not price and src == "DBMinBuyout" then
        local okFb, fbVal = pcall(tsm.GetCustomPriceValue, "DBMarket", itemStr)
        if okFb then price = safeNum(fbVal) end
    end
    if not price then return nil end

    local saleRate
    local okSR, sr = pcall(tsm.GetCustomPriceValue, "DBRegionSaleRate", itemStr)
    if okSR and ns.PlainNum(sr) and sr >= 0 then
        saleRate = sr / 100
    end
    return price, false, saleRate
end

-- Auctionator's age APIs return nil once a listing has aged out. If the
-- method exists, a missing or failed age check cannot confirm a fresh price.
local function auctionatorStale(v1, link, id, staleDays)
    local fn, key
    if link and type(v1.GetAuctionAgeByItemLink) == "function" then
        fn, key = v1.GetAuctionAgeByItemLink, link
    elseif id and type(v1.GetAuctionAgeByItemID) == "function" then
        fn, key = v1.GetAuctionAgeByItemID, id
    else
        return false
    end
    local ok, days = pcall(fn, CALLER_ID, key)
    return not ok or not ns.PlainNum(days) or days < 0 or days >= (staleDays or 2)
end

local function queryAuctionator(itemLink, itemID, staleDays, exactLink)
    local v1 = auctionatorAPI()
    if v1 and type(v1.GetAuctionPriceByItemLink) == "function" then
        local price, pricedLink
        if itemLink then
            local ok, v = pcall(v1.GetAuctionPriceByItemLink, CALLER_ID, itemLink)
            if ok then price, pricedLink = safeNum(v), itemLink end
        end
        -- For a suffix the ID may veto an old quote, never supply its price.
        if not price and not exactLink and type(itemID) == "number" and type(v1.GetAuctionPriceByItemID) == "function" then
            local ok, v = pcall(v1.GetAuctionPriceByItemID, CALLER_ID, itemID)
            if ok then price, pricedLink = safeNum(v), nil end
        end
        if not price then return nil end

        if type(v1.GetAuctionAgeByItemID) ~= "function" then pricedLink = itemLink end
        return price, auctionatorStale(v1, pricedLink, itemID, staleDays), nil
    end

    if type(Atr_GetAuctionPrice) == "function" and itemLink then
        local ok, v = pcall(Atr_GetAuctionPrice, itemLink)
        if ok then return safeNum(v), false, nil end
    end
    return nil
end

local function expired(at, staleDays, scope)
    return ns.PlainNum(at) and at > 0 and scopeNow(scope) - at >= (staleDays or 2) * 86400
end

local function queryNaowh(itemLink, itemID, staleDays, scope)
    local nf = NaowhForever
    if type(nf) ~= "table" or type(nf.AuctionPrice) ~= "function" then return nil end
    local id = resolveItemID(itemLink, itemID)
    if not id then return nil end
    local ok, val, at = pcall(nf.AuctionPrice, id, itemLink)
    if not ok then return nil end
    local price = safeNum(val)
    if not price then return nil end
    return price, expired(at, staleDays, scope), nil
end

local function queryGoldwright(itemLink, itemID, staleDays, scope)
    if not isAvailableScoped("goldwright", scope) then return nil end
    local gw = _G.GoldwrightAPI
    local q = itemLink or itemID
    if not q then return nil end

    local price, stale = nil, false
    if type(gw.GetPriceInfo) == "function" then
        local ok, info = pcall(gw.GetPriceInfo, q)
        if (not ok or type(info) ~= "table") and itemLink and itemID then
            ok, info = pcall(gw.GetPriceInfo, itemID)
        end
        if ok and type(info) == "table" then
            price = safeNum(info.normal) or safeNum(info.market) or safeNum(info.min)
            stale = expired(info.time, staleDays, scope)
        end
    end
    if not price and type(gw.GetPrice) == "function" then
        local ok, val = pcall(gw.GetPrice, q, "normal")
        if ok then price = safeNum(val) end
        if not price and itemLink and itemID then
            ok, val = pcall(gw.GetPrice, itemID, "normal")
            if ok then price = safeNum(val) end
        end
    end
    if not price then return nil end
    return price, stale, nil
end

local function ahdbHouse(adb, scope)
    if scope then
        resetScopeIfStale(scope)
        if scope.ahdbHouse then return scope.ahdbHouse end
    end
    local out
    if type(adb.PlayerHouse) == "function" then
        local ok, house = pcall(adb.PlayerHouse, adb)
        if ok and ns.PlainStr(house) and house ~= "" then out = house end
    end
    if not out and type(_G.UnitFactionGroup) == "function" then
        local ok, faction = pcall(_G.UnitFactionGroup, "player")
        if ok and ns.PlainStr(faction) and faction ~= "" then out = faction end
    end
    out = out or "Neutral"
    if scope then scope.ahdbHouse = out end
    return out
end

local function ahdbSuffixKey(adb, link, id)
    if not link or type(adb.SuffixKey) ~= "function" then return nil end
    local ok, sk = pcall(adb.SuffixKey, adb, link)
    if not ok or not ns.PlainStr(sk) or sk == "" then return nil end
    if id then
        local prefix = id .. ":"
        if #sk <= #prefix or sk:find(prefix, 1, true) ~= 1 then return nil end
    end
    return sk
end

-- AuctionDB (AHDB) WoW Forever v2.x exposes LastPrice(key, house) -> { ts, min, median, qty }
-- and SuffixKey(link) -> "itemID:bonusIDs". Legacy MoLib builds expose AHGetAuctionInfoByLink(link).
local function queryAHDB(itemLink, itemID, staleDays, exactLink, scope)
    if not isAvailableScoped("ahdb", scope) then return nil end
    local adb = _G.AuctionDB
    local id = resolveItemID(itemLink, itemID)

    if type(adb.LastPrice) == "function" then
        local house = ahdbHouse(adb, scope)
        local suffixKey = ahdbSuffixKey(adb, itemLink, id)
        if suffixKey then
            local ok, p = pcall(adb.LastPrice, adb, suffixKey, house)
            if ok and type(p) == "table" then
                local price = safeNum(p[2])
                if price then return price, expired(p[1], staleDays, scope), nil end
            end
        end
        if exactLink then return nil end
        if id then
            local ok, p = pcall(adb.LastPrice, adb, id, house)
            if ok and type(p) == "table" then
                local price = safeNum(p[2])
                if price then return price, expired(p[1], staleDays, scope), nil end
            end
        end
    end

    if not exactLink and type(adb.AHGetAuctionInfoByLink) == "function" then
        local link = itemLink
        if not link and id then
            local meta = getItemInfoSafe(nil, id, scope)
            link = (meta and meta.link) or ("item:" .. id)
        end
        if link then
            local ok, info = pcall(adb.AHGetAuctionInfoByLink, adb, link)
            if ok and type(info) == "table" and info.found ~= false then
                local price = safeNum(info.minBuyout)
                if price then return price, expired(info.ts, staleDays, scope), nil end
            end
        end
    end
    return nil
end

local function queryAuctioneer(itemLink)
    local auc = AucAdvanced
    if not itemLink or type(auc) ~= "table" or type(auc.API) ~= "table"
        or type(auc.API.GetMarketValue) ~= "function" then return nil end
    local ok, v = pcall(auc.API.GetMarketValue, itemLink)
    if ok then return safeNum(v), false, nil end
    return nil
end

local function callAuxForever(fn, itemLink, itemID)
    local q = itemLink or itemID
    if not q then return nil, nil end
    local ok, p, age = pcall(fn, q)
    local price = ok and safeNum(p) or nil
    local days = (ok and ns.PlainNum(age) and age >= 0) and age or nil
    if not price and itemLink and itemID then
        ok, p, age = pcall(fn, itemID)
        if ok then
            price = safeNum(p)
            days = (ns.PlainNum(age) and age >= 0) and age or nil
        end
    end
    return price, days
end

local function queryAux(itemLink, itemID, staleDays, scope)
    local api = _G.AuxForeverAPI
    if type(api) == "table"
        and (type(api.GetLatestPrice) == "function" or type(api.GetUsualPrice) == "function") then
        local ready
        if scope then
            resetScopeIfStale(scope)
            ready = scope.auxReady
        end
        if ready == nil then
            if type(api.IsReady) == "function" then
                local okR, r = pcall(api.IsReady)
                ready = okR and (r == true)
            else
                ready = true
            end
            if scope then scope.auxReady = ready end
        end
        if ready then
            local limit = staleDays or 2
            local latestP, latestAge
            if type(api.GetLatestPrice) == "function" then
                latestP, latestAge = callAuxForever(api.GetLatestPrice, itemLink, itemID)
            end
            local latestStale = (latestAge ~= nil and latestAge >= limit)
            if latestP and not latestStale then
                return latestP, false, nil
            end
            if type(api.GetUsualPrice) == "function" then
                local usualP, usualAge = callAuxForever(api.GetUsualPrice, itemLink, itemID)
                if usualP then
                    return usualP, (usualAge ~= nil and usualAge >= limit), nil
                end
            end
            if latestP then
                return latestP, latestStale, nil
            end
        end
    end
    if type(aux) == "table" then
        local hist = (type(aux.core) == "table" and aux.core.history) or aux.history
        if type(hist) == "table" then
            local fn = hist.market_value or hist.value
            if type(fn) == "function" then
                local key = itemID and (itemID .. ":0") or itemLink
                local ok, v = pcall(fn, key)
                if ok then return safeNum(v), false, nil end
            end
        end
    end
    return nil
end

-- Classic / WoW Forever (1.60.1) disenchant expectation table per itemLevel bracket
-- (aligned with Goldwright 1.60.1 & NaowhForever data): { maxIlvl, { { matItemID, expectedQty }, ... } }.
local FOREVER_DE_UNCOMMON_ARMOR = {
    { 15, { { 10940, 1.20  }, { 10938, 0.30  } } },
    { 20, { { 10940, 1.875 }, { 10939, 0.30  }, { 10978, 0.05 } } },
    { 25, { { 10940, 3.75  }, { 10998, 0.225 }, { 10978, 0.10 } } },
    { 30, { { 11083, 1.125 }, { 11082, 0.30  }, { 11084, 0.05 } } },
    { 35, { { 11083, 2.625 }, { 11134, 0.30  }, { 11138, 0.05 } } },
    { 40, { { 11137, 1.125 }, { 11135, 0.30  }, { 11139, 0.05 } } },
    { 45, { { 11137, 2.625 }, { 11174, 0.30  }, { 11177, 0.05 } } },
    { 50, { { 11176, 1.125 }, { 11175, 0.30  }, { 11178, 0.05 } } },
    { 55, { { 11176, 2.625 }, { 16202, 0.30  }, { 14343, 0.05 } } },
    { 60, { { 16204, 1.125 }, { 16203, 0.30  }, { 14344, 0.05 } } },
    { 99, { { 16204, 2.625 }, { 16203, 0.50  }, { 14344, 0.05 } } },
}

local FOREVER_DE_UNCOMMON_WEAPON = {
    { 15, { { 10938, 1.20  }, { 10940, 0.30  } } },
    { 20, { { 10939, 1.125 }, { 10940, 0.50  }, { 10978, 0.05 } } },
    { 25, { { 10998, 1.125 }, { 10940, 0.75  }, { 10978, 0.10 } } },
    { 30, { { 11082, 1.125 }, { 11083, 0.30  }, { 11084, 0.05 } } },
    { 35, { { 11134, 1.125 }, { 11083, 0.70  }, { 11138, 0.05 } } },
    { 40, { { 11135, 1.125 }, { 11137, 0.30  }, { 11139, 0.05 } } },
    { 45, { { 11174, 1.125 }, { 11137, 0.70  }, { 11177, 0.05 } } },
    { 50, { { 11175, 1.125 }, { 11176, 0.30  }, { 11178, 0.05 } } },
    { 55, { { 16202, 1.125 }, { 11176, 0.77  }, { 14343, 0.03 } } },
    { 60, { { 16203, 1.125 }, { 16204, 0.33  }, { 14344, 0.03 } } },
    { 99, { { 16203, 1.875 }, { 16204, 0.77  }, { 14344, 0.03 } } },
}

local FOREVER_DE_RARE = {
    { 25, { { 10978, 1.0   } } },
    { 30, { { 11084, 1.0   } } },
    { 35, { { 11138, 1.0   } } },
    { 40, { { 11139, 1.0   } } },
    { 45, { { 11177, 1.0   } } },
    { 50, { { 11178, 1.0   } } },
    { 55, { { 14343, 1.0   } } },
    { 60, { { 14344, 1.0   } } },
    { 99, { { 14344, 0.995 }, { 20725, 0.005 } } },
}

-- Every possible result, for a cast whose target is still unknown.
local disenchantMats = {}
for _, brackets in ipairs({ FOREVER_DE_UNCOMMON_ARMOR, FOREVER_DE_UNCOMMON_WEAPON, FOREVER_DE_RARE }) do
    for _, bracket in ipairs(brackets) do
        for _, mat in ipairs(bracket[2]) do disenchantMats[mat[1]] = true end
    end
end

local function lookupDisenchantMats(quality, classID, ilvl)
    if not ns.PlainNum(ilvl) or ilvl < 5 then return nil end
    if classID ~= 2 and classID ~= 4 then return nil end
    local tbl
    if quality == 2 then
        tbl = (classID == 2) and FOREVER_DE_UNCOMMON_WEAPON or FOREVER_DE_UNCOMMON_ARMOR
    elseif quality == 3 then
        tbl = FOREVER_DE_RARE
    else
        return nil
    end
    for i = 1, #tbl do
        if ilvl <= tbl[i][1] then return tbl[i][2] end
    end
    return tbl[#tbl][2]
end

-- Limit a pending disenchant to its actual material bracket, including
-- the two alternative results in Auctionator's Forever data (see below).
function Prices.IsDisenchantMaterial(item, id)
    if not item then return disenchantMats[id] == true end
    local mats = lookupDisenchantMats(item.quality, item.classID, item.itemLevel)
    if not mats then return false end
    for i = 1, #mats do
        if id == mats[i][1] then return true end
    end
    if item.quality == 3 and item.itemLevel >= 56 then return id == 20725 end
    return item.quality == 2 and item.classID == 2 and item.itemLevel >= 21 and item.itemLevel <= 30 and id == 10939
end

-- Both intact items and disenchant materials use the same source order, age
-- checks and stop at the user's vendor fallback. Only prices are returned here.
local function hasMaterialSource(db)
    for _, key in ipairs(db.priority or DEFAULT_PRIORITY) do
        if key == "vendor" then break end
        if not db.enabled or db.enabled[key] ~= false then
            if Prices.IsAvailable(key) or (key == "bbb" and Broker.Present()) then return true end
            -- A loading provider is not the same as opting into vendor-only prices.
            local gw, auxAPI, adb = _G.GoldwrightAPI, _G.AuxForeverAPI, _G.AuctionDB
            if key == "goldwright" and type(gw) == "table" and type(gw.GetPrice) == "function" then return true end
            if key == "ahdb" and type(adb) == "table" and type(adb.LastPrice) == "function" then return true end
            if key == "aux" and type(auxAPI) == "table" and
                (type(auxAPI.GetLatestPrice) == "function" or type(auxAPI.GetUsualPrice) == "function") then return true end
            if key == "auctionator" then
                local v1 = auctionatorAPI()
                if v1 and (type(v1.GetAuctionPriceByItemID) == "function"
                    or type(v1.GetDisenchantPriceByItemLink) == "function"
                    or type(v1.GetDisenchantPriceByItemID) == "function") then return true end
            end
        end
    end
    return false
end

-- Auctionator 360 can silently fall back to the base item even when given
-- a complete link. Its exact-data check alone also accepts a base-only key
-- if the suffix couldn't be resolved (for example during an item cache miss).
local function auctionatorVariant(link, id)
    local v1 = auctionatorAPI()
    if not v1 or type(v1.IsAuctionDataExactByItemLink) ~= "function" then return false end
    local ok, exact = pcall(v1.IsAuctionDataExactByItemLink, CALLER_ID, link)
    if not ok or ns.IsSecret(exact) or exact ~= true then return false end
    local utilities = Auctionator.Utilities
    if type(utilities) ~= "table" or type(utilities.DBKeyFromLink) ~= "function" then return false end
    local resolved = false
    local prefix = "gr:" .. id .. ":"
    local prefixLen = #prefix
    ok = pcall(utilities.DBKeyFromLink, link, function(keys)
        local first = type(keys) == "table" and keys[1]
        resolved = ns.PlainStr(first) and #first > prefixLen and first:find(prefix, 1, true) == 1
    end)
    return ok and resolved
end

-- Only providers that can distinguish the exact random suffix may clear
-- an action. Other estimates can still protect an expensive item.
local function queryVariant(link, id, db, scope)
    for rank, key in ipairs(db.priority or DEFAULT_PRIORITY) do
        if key == "vendor" then break end
        if not db.enabled or db.enabled[key] ~= false then
            if key == "bbb" and link and ns.Tracker.HasGearVariant(link) then
                local v, source, stale = Broker.Price(link, id, db.staleDays)
                if v then return v, source, stale, rank end
            elseif key == "auctionator" and auctionatorVariant(link, id) then
                local v, stale = queryAuctionator(link, id, db.staleDays, true)
                if v then return v, "ATR", stale, rank end
            elseif key == "naowh" and type(NaowhForever) == "table" and type(NaowhForever.AuctionSuffixPrice) == "function" then
                local ok, value, at = pcall(NaowhForever.AuctionSuffixPrice, id, link)
                local price = ok and safeNum(value)
                if price then return price, "NF", expired(at, db.staleDays, scope), rank end
            elseif key == "ahdb" then
                local v, stale = queryAHDB(link, id, db.staleDays, true, scope)
                if v then return v, "AHDB", stale, rank end
            end
        end
    end
end

local function queryAuction(itemLink, id, db, limit, scope, first)
    local prio = db.priority or DEFAULT_PRIORITY
    local enabled = db.enabled or {}
    for i = first or 1, limit or #prio do
        local srcKey = prio[i]
        if srcKey == "vendor" then break end
        if enabled[srcKey] ~= false then
            if srcKey == "tsm" then
                local v, stale, rate = queryTSM(itemLink, id, db.tsmSource, scope)
                if v then return v, "TSM", stale, rate end
            elseif srcKey == "auctionator" then
                local v, stale = queryAuctionator(itemLink, id, db.staleDays)
                if v then return v, "ATR", stale end
            elseif srcKey == "naowh" then
                local v, stale = queryNaowh(itemLink, id, db.staleDays, scope)
                if v then return v, "NF", stale end
            elseif srcKey == "goldwright" then
                local v, stale = queryGoldwright(itemLink, id, db.staleDays, scope)
                if v then return v, "GW", stale end
            elseif srcKey == "ahdb" then
                local v, stale = queryAHDB(itemLink, id, db.staleDays, false, scope)
                if v then return v, "AHDB", stale end
            elseif srcKey == "auctioneer" and isAvailableScoped("auctioneer", scope) then
                local link = itemLink
                if not link and id then
                    local meta = getItemInfoSafe(nil, id, scope)
                    link = (meta and meta.link) or ("item:" .. id)
                end
                local v, stale = queryAuctioneer(link)
                if v then return v, "AUC", stale end
            elseif srcKey == "bbb" then
                local v, source, stale = Broker.Price(itemLink, id, db.staleDays)
                if v then return v, source, stale end
            elseif srcKey == "aux" then
                local v, stale = queryAux(itemLink, id, db.staleDays, scope)
                if v then return v, "AUX", stale end
            end
        end
    end
    return nil, nil
end

local function queryDirectDisenchant(srcKey, itemLink, itemID, meta, scope)
    if srcKey == "auctionator" then
        -- Auctionator 360 switches to expansion materials above level 65.
        -- Let the Forever table price these drops from the same AH sources.
        if meta and meta.itemLevel and meta.itemLevel > 65 then return end
        local v1 = auctionatorAPI()
        if v1 then
            if itemLink and type(v1.GetDisenchantPriceByItemLink) == "function" then
                local ok, v = pcall(v1.GetDisenchantPriceByItemLink, CALLER_ID, itemLink)
                local sv = ok and safeNum(v)
                if sv then return sv, "ATR-DE" end
            end
            if type(itemID) == "number" and type(v1.GetDisenchantPriceByItemID) == "function" then
                local ok, v = pcall(v1.GetDisenchantPriceByItemID, CALLER_ID, itemID)
                local sv = ok and safeNum(v)
                if sv then return sv, "ATR-DE" end
            end
        end
    elseif srcKey == "tsm" then
        local tsm = TSM_API
        if type(tsm) == "table" and type(tsm.GetCustomPriceValue) == "function" then
            local itemStr = itemID and ("i:" .. itemID) or nil
            if itemLink and type(tsm.ToItemString) == "function" then
                local okS, s = pcall(tsm.ToItemString, itemLink)
                if okS and ns.PlainStr(s) then itemStr = s end
            end
            if itemStr then
                local ok, v = pcall(tsm.GetCustomPriceValue, "Destroy", itemStr)
                local sv = ok and safeNum(v)
                if sv then return sv, "TSM-DE" end
            end
        end
    elseif srcKey == "goldwright" then
        if isAvailableScoped("goldwright", scope) then
            local gw = _G.GoldwrightAPI
            local q = itemLink or itemID
            if q and type(gw.GetPrice) == "function" then
                local ok, v = pcall(gw.GetPrice, q, "disenchant")
                local sv = ok and safeNum(v)
                if sv then return sv, "GW-DE" end
                if itemLink and itemID then
                    ok, v = pcall(gw.GetPrice, itemID, "disenchant")
                    sv = ok and safeNum(v)
                    if sv then return sv, "GW-DE" end
                end
            end
        end
    end
    return nil, nil
end

local DIRECT_DE_SOURCES = { auctionator = true, tsm = true, goldwright = true }

-- A direct estimate can omit unknown materials. Check the underlying
-- price ages when the installed API supports it, including for bound items.
local function directMaterialStatus(key, meta, staleDays, scan, scope)
    local v1 = key == "auctionator" and auctionatorAPI()
    local gw = key == "goldwright" and _G.GoldwrightAPI
    if not meta or not ((v1 and type(v1.GetAuctionAgeByItemID) == "function")
        or (gw and type(gw.GetPriceInfo) == "function")) then return end
    local mats = lookupDisenchantMats(meta.quality, meta.classID, meta.itemLevel)
    if not mats then return end
    -- Check the materials actually used by Auctionator's direct quote. Its
    -- 56–65 blue bracket already includes the chance of a Nexus Crystal.
    if v1 and meta.quality == 3 and meta.itemLevel >= 56 then
        mats = FOREVER_DE_RARE[#FOREVER_DE_RARE][2]
    end
    local batchMatStatus = scanCache(scan, key)
    local status
    for i = 1, #mats do
        local id = mats[i][1]
        if v1 then
            -- The same adapter uses Greater Magic Essence for 21–30 weapons.
            if meta.classID == 2 and (id == 10998 or id == 11082) then id = 10939 end
            local cached = batchMatStatus and batchMatStatus[id]
            local isStale
            if cached ~= nil then
                isStale = cached == "stale"
            else
                isStale = auctionatorStale(v1, nil, id, staleDays)
                if batchMatStatus then batchMatStatus[id] = isStale and "stale" or false end
            end
            if isStale then return "stale" end
        else
            local cached = batchMatStatus and batchMatStatus[id]
            if cached == nil then
                local ok, info = pcall(gw.GetPriceInfo, id)
                if not ok or type(info) ~= "table" then
                    cached = "partial"
                elseif expired(info.time, staleDays, scope) then
                    cached = "stale"
                elseif not (safeNum(info.normal) or safeNum(info.market) or safeNum(info.min)) then
                    cached = "partial"
                else
                    cached = false
                end
                if batchMatStatus then batchMatStatus[id] = cached end
            end
            if cached == "stale" then return "stale"
            elseif cached == "partial" then status = "partial" end
        end
    end
    return status
end

local function materialEstimate(m, db, scan, limit, scope)
    if not m then return nil, nil end
    local mats = lookupDisenchantMats(m.quality, m.classID, m.itemLevel)
    if not mats then return nil, nil end

    local total = 0
    local pricedCount = 0
    local status
    local bestSrc, bestContrib = nil, -1
    -- Every Forever DE bracket has at most 3 materials: track per-source sums without a table.
    local s1, t1, s2, t2, t3
    local batchMatAuction = scanCache(scan, "materials")
    if batchMatAuction and limit then
        -- A failed lookup in the first few sources is not a cache miss
        -- for the full list (or vice versa) on the next item in this scan.
        local key = -limit
        if not batchMatAuction[key] then batchMatAuction[key] = {} end
        batchMatAuction = batchMatAuction[key]
    end
    for i = 1, #mats do
        local matID, expectedQty = mats[i][1], mats[i][2]
        local matPrice, matSrc, stale
        local memo = batchMatAuction and batchMatAuction[matID]
        if memo then
            matPrice, matSrc, stale = memo[1], memo[2], memo[3]
        else
            matPrice, matSrc, stale = queryAuction(nil, matID, db, limit, scope)
            if batchMatAuction then
                batchMatAuction[matID] = { matPrice or false, matSrc, stale }
            end
        end
        if matPrice then
            if stale then status = "stale" end
            local contrib = matPrice * expectedQty
            total = total + contrib
            pricedCount = pricedCount + 1
            if matSrc then
                local sum
                if s1 == nil or s1 == matSrc then
                    s1 = matSrc; t1 = (t1 or 0) + contrib; sum = t1
                elseif s2 == nil or s2 == matSrc then
                    s2 = matSrc; t2 = (t2 or 0) + contrib; sum = t2
                else
                    t3 = (t3 or 0) + contrib; sum = t3
                end
                if sum > bestContrib then
                    bestContrib = sum
                    bestSrc = matSrc
                end
            end
        end
    end
    if pricedCount == 0 then return nil, nil end
    local rounded = safeNum(total)
    if not rounded then return nil, nil end
    if pricedCount < #mats and not status then status = "partial" end
    return rounded, (bestSrc or "EST") .. "-DE", status
end

-- A provider without a direct DE API can still price the whole yield.
-- Only a complete, current estimate from earlier sources outranks a direct quote.
local function queryDisenchant(itemLink, itemID, meta, scan, scope)
    local db = ns.db and ns.db.prices or {}
    local activeScope = scope or scan or evtState.scope
    local resolvedID = resolveItemID(itemLink, itemID)
    local m = meta or getItemInfoSafe(itemLink, resolvedID, activeScope)
    local earlier
    for rank, key in ipairs(db.priority or DEFAULT_PRIORITY) do
        if key == "vendor" then break end
        if not db.enabled or db.enabled[key] ~= false then
            if DIRECT_DE_SOURCES[key] then
                local v, tag = queryDirectDisenchant(key, itemLink, resolvedID, m, activeScope)
                if v then
                    if earlier then
                        local estimate, source, status = materialEstimate(m, db, scan, rank - 1, activeScope)
                        if estimate and not status then return estimate, source end
                    end
                    return v, tag, directMaterialStatus(key, m, db.staleDays, scan, activeScope)
                end
            end
            earlier = earlier or isAvailableScoped(key, activeScope)
        end
    end
    return materialEstimate(m, db, scan, nil, activeScope)
end

-- Auction prices and the expected material yield are gross. Deduct the cut
-- once per outcome, rounded to the nearest copper, before comparing profits.
local function proceedsPct()
    return ns.db and ns.db.prices.deductAHCut and 95 or 100
end

local function auctionProceeds(gross)
    return floor((gross * proceedsPct() + 50) / 100)
end

function Prices.GetDisenchantValue(itemLink, itemID, meta, scan)
    local deVal, deSrc, status = queryDisenchant(itemLink, itemID, meta, scan, scan or evtState.scope)
    if not deVal then
        return nil, nil, hasMaterialSource(ns.db and ns.db.prices or {}) and "missing" or nil
    end
    return auctionProceeds(deVal), deSrc, status
end

function Prices.GetMinProfitPct()
    return ns.db and ns.db.prices.deMinMarginPct or ns.DEFAULT_MIN_PROFIT_PCT
end

-- An exact margin qualifies. At 0% a tie still favours selling the item intact.
local function minimumProceeds(base, pct)
    return base + max(1, ceil(base * pct / 100))
end

function Prices.MeetsMinProfit(net, base)
    return ns.PlainNum(net) and ns.PlainNum(base) and base >= 0
        and net >= minimumProceeds(base, Prices.GetMinProfitPct())
end

-- Invert auctionProceeds for the example on each margin button. Show the
-- smallest listing price whose rounded payout reaches the required gain.
function Prices.MinAuctionPrice(vendor, pct)
    return ceil((minimumProceeds(vendor, pct) * 100 - 50) / proceedsPct())
end

local function isBaseItemKey(itemKey)
    if not itemKey then return true end
    local n = #itemKey
    return n >= 8 and itemKey:byte(n) == 48 and itemKey:byte(n - 1) == 58 and itemKey:find(":", 6, true) == n - 1
end

-- Keep the price for selling the item intact separate from a better material
-- estimate. The tracker, merchant and disenchant button share this decision.
function Prices.GetQuote(itemLink, itemID, refresh, scan, canDisenchant, ignoreRule)
    local key = itemLink or itemID
    if not key then return end
    -- A combined legacy row may share its first link with a later, exact
    -- sale rule. Neither valuation may populate the other's price cache.
    if ignoreRule then key = "estimate:" .. key end
    -- Pricing a parked character's loot must never supply a quote to
    -- the current character's merchant or secure disenchant button.
    local bucket = cache
    if canDisenchant ~= nil and canDisenchant ~= ns.Disenchant.IsEnchanter() then bucket = otherProfession end
    -- PricesReady can turn false without an event. Older versions do not
    -- offer updates at all. Read through on demand while the broker is active.
    local db = ns.db and ns.db.prices or {}
    local liveBroker = Broker.Present() and Broker.UsesPrices(db)
    local cached = not liveBroker and bucket.quotes[key]
    if not refresh and cached and (not cached.retryAt or ns.Now() < cached.retryAt) then return cached end
    -- A cached or saved estimate is never sufficient for a hardware action.
    if bucket.quotes[key] then bucket.quotes[key] = false end
    local scope = scan or evtState.scope
    local matScan = scan or (not refresh and evtState.scope) or nil
    local id = resolveItemID(itemLink, itemID)
    local meta = getItemInfoSafe(itemLink, id, scope)
    if not meta then return end -- Wait for async metadata, including quality and binding.

    local vendor = meta.sellPrice or 0
    local atr = vendor == 0 and auctionatorAPI()
    if atr and type(atr.GetVendorPriceByItemLink) == "function" and itemLink then
        local ok, v = pcall(atr.GetVendorPriceByItemLink, CALLER_ID, itemLink)
        if ok then vendor = safeNum(v) or vendor end
    end
    local q = { value = vendor, saleValue = vendor, source = "VND", isAH = false, stale = false, meta = meta }
    local bound = meta.bindType == 1
    local equipment = meta.classID == 2 or meta.classID == 4
    local gear = (meta.quality == 2 or meta.quality == 3) and equipment
    local overrides = db.vendorOverrides
    local rules = db.itemRules
    local hasRules = (type(overrides) == "table" and next(overrides) ~= nil)
        or (type(rules) == "table" and next(rules) ~= nil)
    local itemKey = (id and (equipment or hasRules)) and ns.Tracker.ItemKey(itemLink or meta.link, id) or nil
    local ruleMode, ruleSell, ruleCopper
    if id and hasRules and not ignoreRule and (not equipment or ns.Tracker.HasGearVariant(itemLink)) then
        ruleMode, ruleSell, ruleCopper = getItemRuleFields(id, itemKey)
    end
    if ruleMode == "custom" then
        local c = max(0, floor(tonumber(ruleCopper) or 0))
        q.value = c
        q.source = "CUSTOM"
        q.isAH = c > 0
        q.priceRule = "custom"
        q.customCopper = c
        q.saleValue = max(vendor, c)
        if gear and canDisenchant == nil and ns.Disenchant then canDisenchant = ns.Disenchant.IsEnchanter() end
        if gear and canDisenchant and c > 0 then
            local de, _, status = Prices.GetDisenchantValue(itemLink, id, meta, matScan)
            q.deValue, q.deStatus = de, status
        end
        if not liveBroker then storeQuote(bucket, key, q) end
        return q
    end
    if ruleMode == "vendor" and ruleSell then
        q.priceRule = "vendor_sell"
        if not liveBroker then storeQuote(bucket, key, q) end
        return q
    end
    if meta.bindType == 4 or (meta.quality == 0 and ruleMode ~= "market") then
        if ruleMode == "vendor" then q.priceRule = "vendor" end
        if not liveBroker then storeQuote(bucket, key, q) end
        return q
    end
    local vendorRule = ruleMode == "vendor" and not ruleSell
    local marketRule = ruleMode == "market"
    if vendorRule then q.priceRule = "vendor" end
    if marketRule then q.priceRule = "market" end
    -- Optional replacement valuation: price soulbound Demonic Runes at the full
    -- Dark Rune AH buy price (no 5% seller cut) while keeping saleValue at vendor.
    if id == Prices.DEMONIC_RUNE_ID and db.demonicRuneAsDarkRune == true and not vendorRule then
        local darkMeta = getItemInfoSafe(nil, Prices.DARK_RUNE_ID, scope)
        local gross, src, stale, rate = queryAuction(darkMeta and darkMeta.link or nil, Prices.DARK_RUNE_ID, db, nil, scope)
        if gross and gross > vendor then
            q.value, q.source, q.isAH = gross, src, true
            q.stale, q.saleRate = stale == true, rate
            q.hasQuote = not q.stale
            q.proxyItemID = Prices.DARK_RUNE_ID
        elseif not gross then
            q.retryAt = ns.Now() + 60
        end
        if not liveBroker then storeQuote(bucket, key, q) end
        return q
    end
    local lowDemand = false
    if not bound then
        local variant = equipment and id and not isBaseItemKey(itemKey)
        local gross, src, stale, rate, rank
        if variant then gross, src, stale, rank = queryVariant(itemLink or meta.link, id, db, scope) end
        if stale and rank > 1 then
            -- An earlier estimate may still be useful for GPH. The exact
            -- variant stays stale for both the merchant and disenchant checks.
            local estimate, source, old, saleRate = queryAuction(itemLink, id, db, rank - 1, scope)
            if estimate and not old then
                gross, src, stale, rate = estimate, source, false, saleRate
                q.missingAuction, q.stale = true, true
            end
        end
        if not gross then
            gross, src, stale, rate = queryAuction(itemLink, id, db, nil, scope)
            if variant and gross then q.missingAuction = true end
        end
        if gross then
            local net = auctionProceeds(gross)
            local worthListing = Prices.MeetsMinProfit(net, vendor)
            local isStale = q.stale or stale == true
            q.saleRate = rate
            q.hasQuote = not isStale and not q.missingAuction
            if marketRule then
                q.stale = isStale
                if net > 0 then
                    q.saleValue = max(vendor, net)
                    q.value, q.source, q.isAH = net, src, true
                end
            elseif vendorRule then
                q.marketStale = isStale
                q.stale = false
                q.ahBelowMinimum = q.hasQuote and not worthListing
                if worthListing then q.saleValue = net end
            else
                lowDemand = gear and db.protectTrashBoE ~= false
                    and (stale or (ns.PlainNum(rate) and rate < 0.03))
                q.stale = isStale
                q.ahBelowMinimum = q.hasQuote and not worthListing
                -- A slow market can temper the GPH estimate. It must never
                -- discount the intact item when selling or disenchanting it.
                if worthListing then q.saleValue = net end
                if worthListing and not lowDemand then q.value, q.source, q.isAH = net, src, true end
            end
        elseif marketRule then
            q.marketMissing = true
        end
        -- Some sources have no update event. Retry only this exact link
        -- when it is requested again, never poll the whole loot list.
        if (not gross or q.missingAuction) and not vendorRule then
            q.retryAt = ns.Now() + 60
        end
    elseif marketRule then
        q.marketMissing = true
    end

    -- For ordinary tradeable gear the tracker counts the intact item. The
    -- advisor shows the extra gain separately until materials actually drop.
    -- BoP and low-demand gear keep their configurable material valuations.
    if gear and canDisenchant == nil and ns.Disenchant then canDisenchant = ns.Disenchant.IsEnchanter() end
    if gear and canDisenchant then
        local de, src, status = Prices.GetDisenchantValue(itemLink, id, meta, matScan)
        q.deValue, q.deStatus = de, status
        if not vendorRule and not (marketRule and q.isAH)
            and (lowDemand or (bound and db.bopUseDisenchant))
            and status ~= "stale" and Prices.MeetsMinProfit(de, vendor) then
            q.value, q.source, q.isAH = de, src, false
        end
    end
    if not liveBroker then storeQuote(bucket, key, q) end
    return q
end

-- Live AH preview for the right-click pricing menu (independent of active rule).
-- Returns: netCopper, srcShort, stale, isBound, isFallback
function Prices.GetMarketPreview(itemLink, itemID)
    local db = ns.db and ns.db.prices or {}
    local id = resolveItemID(itemLink, itemID)
    local meta = getItemInfoSafe(itemLink, id)
    if not meta then return nil, nil, false, false, false end
    if meta.bindType == 1 or meta.bindType == 4 then
        return nil, nil, false, true, false
    end
    local equipment = meta.classID == 2 or meta.classID == 4
    local itemKey = (id and equipment) and ns.Tracker.ItemKey(itemLink or meta.link, id) or nil
    local variant = equipment and id and not isBaseItemKey(itemKey)
    local gross, src, stale, rank, fallback
    if variant then gross, src, stale, rank = queryVariant(itemLink or meta.link, id, db) end
    if stale and rank and rank > 1 then
        local est, estSrc, old = queryAuction(itemLink or meta.link, id, db, rank - 1)
        if est and not old then
            gross, src, stale, fallback = est, estSrc, true, true
        end
    end
    if not gross then
        gross, src, stale = queryAuction(itemLink or meta.link, id, db)
        if variant and gross then fallback = true end
    end
    if not gross then return nil, nil, false, false, false end
    return auctionProceeds(gross), src, stale == true, false, fallback == true
end

-- Returns: unitValue (copper), sourceShort, isAH, stale, saleRate, meta, quote
function Prices.Evaluate(itemLink, itemID, refresh, scan, canDisenchant, ignoreRule)
    local q = Prices.GetQuote(itemLink, itemID, refresh, scan, canDisenchant, ignoreRule)
    if not q then return 0, "VND", false, false, nil, nil end
    return q.value, q.source, q.isAH, q.stale, q.saleRate, q.meta, q
end

-- An old quote below the vendor still counts for everything but gear.
function Prices.PrefersVendor(source, stale, meta)
    return source == "VND" and (not stale or not meta or (meta.classID ~= 2 and meta.classID ~= 4))
end

function Prices.FarAboveVendor(net, vendor)
    return ns.PlainNum(net) and ns.PlainNum(vendor) and net > vendor and net * 2 >= vendor * 3
end

-- The first source wins, but an old low price of it must not sell something another
-- source values far higher. A little more is no reason to hold the item back.
function Prices.OtherSourceHigher(link, id, vendor, scan)
    local db = ns.db and ns.db.prices or {}
    local enabled = db.enabled or {}
    local function high(gross) return gross and Prices.FarAboveVendor(auctionProceeds(gross), vendor) end
    for i, key in ipairs(db.priority or DEFAULT_PRIORITY) do
        if key == "vendor" then break end
        if high((queryAuction(link, id, db, i, scan, i))) then return true end
        local api = key == "aux" and enabled.aux ~= false and _G.AuxForeverAPI
        if type(api) == "table" and type(api.GetLatestPrice) == "function"
            and high((callAuxForever(api.GetLatestPrice, link, id))) then return true end
    end
    return false
end

-- A low quote can become profitable after a margin change. Remember that a
-- price existed even if the current estimate is vendor, but never reuse it.
function Prices.RememberQuotes(record, quote)
    record.missingPrice = quote.retryAt and quote.priceRule ~= "vendor" or nil
    -- "high" is a price far above the vendor. Only a current quote clears it.
    local vendor = quote.meta.sellPrice
    if quote.hasQuote or quote.stale or (quote.missingAuction and quote.saleValue > vendor) then
        if Prices.FarAboveVendor(quote.saleValue, vendor) then record.hadQuote = "high"
        elseif quote.hasQuote or not record.hadQuote then record.hadQuote = true end
    end
    if quote.deValue then record.hadDE = true end
end

function Prices.HasMarketSource()
    return hasMaterialSource(ns.db.prices)
end

function Prices.MovePriority(index, delta)
    if not ns.db then return end
    local p = ns.db.prices.priority
    local target = index + delta
    if index < 1 or index > #p or target < 1 or target > #p then return end
    p[index], p[target] = p[target], p[index]
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
end

function Prices.MovePriorityTo(fromIndex, toIndex)
    if not ns.db then return end
    local p = ns.db.prices.priority
    if type(p) ~= "table" then return end
    if fromIndex < 1 or fromIndex > #p or toIndex < 1 or toIndex > #p or fromIndex == toIndex then
        return
    end
    local item = table.remove(p, fromIndex)
    table.insert(p, toIndex, item)
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
end

function Prices.SetEnabled(key, on)
    if not ns.db or key == "vendor" then return end
    ns.db.prices.enabled[key] = on and true or false
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
end

ns.On("LOGIN", Broker.Connect)
ns.On("LOGIN", function()
    registerAuctionatorCallback()
    registerNaowhCallback()
    registerGoldwrightCallback()
    registerAHDBCallback()
    ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
        Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end)
end)
