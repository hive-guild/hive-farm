-- Prices.lua: ordered WoW Forever price-source cascade (TSM 4.15+, Auctionator v1, NaowhForever, Goldwright, Auctioneer, auxForever/Aux, Vendor).
-- Never uses KiwiFarm-style max() inflation; protects BoP items from AH pricing; pcall-guards all foreign APIs.
local _, ns = ...

local Prices = {}
ns.Prices = Prices

local CALLER_ID = "HIVEFarm"
local DEFAULT_PRIORITY = { "tsm", "auctionator", "naowh", "goldwright", "auctioneer", "aux", "vendor" }
local cache = {}
local atrRegistered = false
local naowhHooked = false
local naowhRefreshPending = false
local goldwrightRegistered = false
local goldwrightRefreshPending = false

local function safeNum(v)
    if ns.PlainNum(v) and v > 0 then
        return math.floor(v + 0.5)
    end
    return nil
end

local function auctionatorAPI()
    local api = type(Auctionator) == "table" and Auctionator.API
    return type(api) == "table" and type(api.v1) == "table" and api.v1 or nil
end

function Prices.IsAvailable(key)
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

function Prices.InvalidateCache()
    for k in pairs(cache) do cache[k] = nil end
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

function Prices.OnAddonLoaded(addonName)
    if addonName == "Auctionator" then
        registerAuctionatorCallback()
    elseif addonName == "NaowhForever" or addonName == "NaowhForever_QoL"
        or addonName == "NaowhForever_Market" or addonName == "NaowhForever_AuctionData" then
        registerNaowhCallback()
    elseif addonName == "Goldwright" then
        registerGoldwrightCallback()
    end
    if addonName == "TradeSkillMaster" or addonName == "Auctionator"
        or addonName == "NaowhForever" or addonName == "NaowhForever_QoL"
        or addonName == "NaowhForever_Market" or addonName == "NaowhForever_AuctionData"
        or addonName == "Goldwright" or addonName == "Auc-Advanced"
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

function Prices.IsVendorOverride(itemID)
    if not ns.db or not ns.db.prices or type(ns.db.prices.vendorOverrides) ~= "table" then
        return false
    end
    local id = ns.PlainNum(itemID) and math.floor(itemID) or nil
    if not id or id <= 0 then return false end
    return ns.db.prices.vendorOverrides[id] == true
end

function Prices.ToggleVendorOverride(itemID)
    if not ns.db then ns.InitDB() end
    local id = ns.PlainNum(itemID) and math.floor(itemID) or nil
    if not id or id <= 0 then return false end
    if type(ns.db.prices.vendorOverrides) ~= "table" then
        ns.db.prices.vendorOverrides = {}
    end
    local on = ns.db.prices.vendorOverrides[id] ~= true
    ns.db.prices.vendorOverrides[id] = on and true or nil
    if not on then
        -- A revoked instruction must also stop queued sales from previous sessions.
        for _, saved in pairs(ns.db.pendingVendor) do
            if type(saved) == "table" then
                for guid, record in pairs(saved) do
                    if type(record) == "table" and record.id == id then saved[guid] = nil end
                end
            end
        end
    end
    Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    return on
end

local function getItemInfoSafe(itemLink, itemID)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, name, link, quality, ilvl, _, _, _, _, _, icon, sellPrice, classID, subClassID, bindType = pcall(fn, itemLink or itemID)
    if (not ok or not ns.PlainStr(name)) and itemLink and ns.PlainNum(itemID) and itemID > 0 then
        ok, name, link, quality, ilvl, _, _, _, _, _, icon, sellPrice, classID, subClassID, bindType = pcall(fn, itemID)
    end
    if not ok or not ns.PlainStr(name) then
        local reqID = resolveItemID(itemLink, itemID)
        if reqID and C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, reqID)
        end
        return nil
    end
    local itemLevel = (ns.PlainNum(ilvl) and ilvl > 0) and math.floor(ilvl) or nil
    if not itemLevel then
        local detFn = (C_Item and C_Item.GetDetailedItemLevelInfo) or _G.GetDetailedItemLevelInfo
        if type(detFn) == "function" then
            local okD, detIlvl = pcall(detFn, itemLink or itemID)
            if okD and ns.PlainNum(detIlvl) and detIlvl > 0 then
                itemLevel = math.floor(detIlvl)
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
    return {
        name = name,
        link = ns.PlainStr(link) and link or itemLink,
        quality = ns.PlainNum(quality) and quality or 1,
        itemLevel = itemLevel,
        icon = ns.Plain(icon) and icon or nil,
        sellPrice = safeNum(sellPrice) or 0,
        saleDataReady = ns.PlainNum(quality) and quality >= 0 and ns.PlainNum(bindType) and cid ~= nil,
        classID = cid,
        subClassID = scid,
        bindType = ns.PlainNum(bindType) and bindType or 0,
    }
end
Prices.GetItemMeta = getItemInfoSafe

local function queryTSM(itemLink, itemID, tsmSource)
    if not Prices.IsAvailable("tsm") then return nil end
    local itemStr
    if type(TSM_API.ToItemString) == "function" and itemLink then
        local ok, s = pcall(TSM_API.ToItemString, itemLink)
        if ok and ns.PlainStr(s) then itemStr = s end
    end
    if not itemStr and itemID then
        itemStr = "i:" .. tostring(itemID)
    end
    if not itemStr then return nil end

    local src = (ns.PlainStr(tsmSource) and tsmSource ~= "") and tsmSource or "DBMinBuyout"
    if type(TSM_API.IsCustomPriceValid) == "function" then
        local okV, valid = pcall(TSM_API.IsCustomPriceValid, src)
        if okV and not valid then src = "DBMinBuyout" end
    end
    local ok, val = pcall(TSM_API.GetCustomPriceValue, src, itemStr)
    local price = ok and safeNum(val) or nil
    if not price and src == "DBMinBuyout" then
        local okFb, fbVal = pcall(TSM_API.GetCustomPriceValue, "DBMarket", itemStr)
        if okFb then price = safeNum(fbVal) end
    end
    if not price then return nil end

    local saleRate
    local okSR, sr = pcall(TSM_API.GetCustomPriceValue, "DBRegionSaleRate", itemStr)
    if okSR and ns.PlainNum(sr) and sr >= 0 then
        saleRate = sr / 100
    end
    return price, false, saleRate
end

local function queryAuctionator(itemLink, itemID, staleDays)
    if not Prices.IsAvailable("auctionator") then return nil end
    local v1 = auctionatorAPI()
    if v1 then
        local price
        if itemLink and type(v1.GetAuctionPriceByItemLink) == "function" then
            local ok, v = pcall(v1.GetAuctionPriceByItemLink, CALLER_ID, itemLink)
            if ok then price = safeNum(v) end
        end
        if not price and type(itemID) == "number" and type(v1.GetAuctionPriceByItemID) == "function" then
            local ok, v = pcall(v1.GetAuctionPriceByItemID, CALLER_ID, itemID)
            if ok then price = safeNum(v) end
        end
        if not price then return nil end

        local stale = false
        if itemLink and type(v1.GetAuctionAgeByItemLink) == "function" then
            local okA, days = pcall(v1.GetAuctionAgeByItemLink, CALLER_ID, itemLink)
            if okA and ns.PlainNum(days) and days >= (staleDays or 2) then
                stale = true
            end
        end
        return price, stale, nil
    end

    if type(Atr_GetAuctionPrice) == "function" and itemLink then
        local ok, v = pcall(Atr_GetAuctionPrice, itemLink)
        if ok then return safeNum(v), false, nil end
    end
    return nil
end

local function queryNaowh(itemLink, itemID, staleDays)
    if not Prices.IsAvailable("naowh") then return nil end
    local id = resolveItemID(itemLink, itemID)
    if not id then return nil end
    local ok, val, at = pcall(NaowhForever.AuctionPrice, id, itemLink)
    if not ok then return nil end
    local price = safeNum(val)
    if not price then return nil end
    local stale = false
    if ns.PlainNum(at) and at > 0 then
        local now = ns.Now()
        local limitSec = (staleDays or 2) * 86400
        if now > at and (now - at) >= limitSec then
            stale = true
        end
    end
    return price, stale, nil
end

local function queryGoldwright(itemLink, itemID, staleDays)
    if not Prices.IsAvailable("goldwright") then return nil end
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
            if price and ns.PlainNum(info.time) and info.time > 0 then
                local now = ns.Now()
                local limitSec = (staleDays or 2) * 86400
                if now > info.time and (now - info.time) >= limitSec then
                    stale = true
                end
            end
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

local function queryAuctioneer(itemLink)
    if not Prices.IsAvailable("auctioneer") or not itemLink then return nil end
    local ok, v = pcall(AucAdvanced.API.GetMarketValue, itemLink)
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

local function queryAux(itemLink, itemID, staleDays)
    if not Prices.IsAvailable("aux") then return nil end
    local api = _G.AuxForeverAPI
    if type(api) == "table"
        and (type(api.GetLatestPrice) == "function" or type(api.GetUsualPrice) == "function") then
        local ready = true
        if type(api.IsReady) == "function" then
            local okR, r = pcall(api.IsReady)
            ready = okR and (r == true)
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
                local key = itemID and (tostring(itemID) .. ":0") or itemLink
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

local function queryMaterialAHPrice(matID, db)
    local prio = db.priority or DEFAULT_PRIORITY
    local enabled = db.enabled or {}
    for i = 1, #prio do
        local srcKey = prio[i]
        if srcKey == "vendor" then break end
        if enabled[srcKey] ~= false then
            if srcKey == "tsm" then
                local v = queryTSM(nil, matID, db.tsmSource)
                if v then return v, "TSM" end
            elseif srcKey == "auctionator" then
                local v = queryAuctionator(nil, matID, db.staleDays)
                if v then return v, "ATR" end
            elseif srcKey == "naowh" then
                local v = queryNaowh(nil, matID, db.staleDays)
                if v then return v, "NF" end
            elseif srcKey == "goldwright" then
                local v = queryGoldwright(nil, matID, db.staleDays)
                if v then return v, "GW" end
            elseif srcKey == "auctioneer" then
                local matMeta = getItemInfoSafe(nil, matID)
                local matLink = (matMeta and matMeta.link) or ("item:" .. tostring(matID))
                local v = queryAuctioneer(matLink)
                if v then return v, "AUC" end
            elseif srcKey == "aux" then
                local v = queryAux(nil, matID, db.staleDays)
                if v then return v, "AUX" end
            end
        end
    end
    return nil, nil
end

local function queryDirectDisenchant(srcKey, itemLink, itemID)
    if srcKey == "auctionator" then
        local v1 = auctionatorAPI()
        if v1 then
            if itemLink and type(v1.GetDisenchantPriceByItemLink) == "function" then
                local ok, v = pcall(v1.GetDisenchantPriceByItemLink, CALLER_ID, itemLink)
                if ok and safeNum(v) then return safeNum(v), "ATR-DE" end
            end
            if type(itemID) == "number" and type(v1.GetDisenchantPriceByItemID) == "function" then
                local ok, v = pcall(v1.GetDisenchantPriceByItemID, CALLER_ID, itemID)
                if ok and safeNum(v) then return safeNum(v), "ATR-DE" end
            end
        end
    elseif srcKey == "tsm" then
        if type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function" then
            local itemStr = itemID and ("i:" .. tostring(itemID)) or nil
            if itemLink and type(TSM_API.ToItemString) == "function" then
                local okS, s = pcall(TSM_API.ToItemString, itemLink)
                if okS and ns.PlainStr(s) then itemStr = s end
            end
            if itemStr then
                local ok, v = pcall(TSM_API.GetCustomPriceValue, "Destroy", itemStr)
                if ok and safeNum(v) then return safeNum(v), "TSM-DE" end
            end
        end
    elseif srcKey == "goldwright" then
        if Prices.IsAvailable("goldwright") then
            local gw = _G.GoldwrightAPI
            local q = itemLink or itemID
            if q and type(gw.GetPrice) == "function" then
                local ok, v = pcall(gw.GetPrice, q, "disenchant")
                if ok and safeNum(v) then return safeNum(v), "GW-DE" end
                if itemLink and itemID then
                    ok, v = pcall(gw.GetPrice, itemID, "disenchant")
                    if ok and safeNum(v) then return safeNum(v), "GW-DE" end
                end
            end
        end
    end
    return nil, nil
end

local DIRECT_DE_SOURCES = { auctionator = true, tsm = true, goldwright = true }
local DIRECT_DE_FALLBACK = { "tsm", "auctionator", "goldwright" }

-- Direct DE APIs first (following user db.priority & enabled flags), then universal
-- Forever 1.60.1 table valued strictly via active AH price sources (never vendor prices; returns nil
-- if 0 materials have AH data, conservatively sums known AH-priced materials when a mat is unpriced).
local function queryDisenchant(itemLink, itemID, meta)
    local db = ns.db and ns.db.prices or {}
    local enabled = db.enabled or {}
    local prio = (type(db.priority) == "table" and #db.priority > 0) and db.priority or DIRECT_DE_FALLBACK
    for i = 1, #prio do
        local srcKey = prio[i]
        if srcKey == "vendor" then break end
        if DIRECT_DE_SOURCES[srcKey] and enabled[srcKey] ~= false then
            local v, tag = queryDirectDisenchant(srcKey, itemLink, itemID)
            if v then return v, tag end
        end
    end

    local resolvedID = resolveItemID(itemLink, itemID)
    local m = meta or getItemInfoSafe(itemLink, resolvedID)
    if not m then return nil, nil end
    local mats = lookupDisenchantMats(m.quality, m.classID, m.itemLevel)
    if not mats then return nil, nil end

    local total = 0
    local pricedCount = 0
    local bestSrc, bestContrib = nil, -1
    local srcTotals = {}
    for i = 1, #mats do
        local matID, expectedQty = mats[i][1], mats[i][2]
        local matPrice, matSrc = queryMaterialAHPrice(matID, db)
        if matPrice then
            local contrib = matPrice * expectedQty
            total = total + contrib
            pricedCount = pricedCount + 1
            if matSrc then
                local sum = (srcTotals[matSrc] or 0) + contrib
                srcTotals[matSrc] = sum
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
    return rounded, (bestSrc or "EST") .. "-DE"
end

function Prices.GetDisenchantValue(itemLink, itemID, meta)
    local deVal, deSrc = queryDisenchant(itemLink, itemID, meta)
    if not deVal then return nil, nil end
    local db = ns.db and ns.db.prices or {}
    if db.deductAHCut then
        deVal = math.floor(deVal * 0.95 + 0.5)
    end
    return deVal, deSrc
end

function Prices.GetDisenchantMinMarginPct()
    local pct = ns.db and ns.db.prices and tonumber(ns.db.prices.deMinMarginPct)
    if not ns.PlainNum(pct) then return 10 end
    if pct < 0 then return 0 end
    if pct > 100 then return 100 end
    return math.floor(pct + 0.5)
end

-- True when disenchanting beats altVal by at least the configured minimum gain margin (%).
-- Exact integer math avoids floating-point rounding quirks; base == 0 accepts any positive DE value.
function Prices.MeetsDisenchantMargin(deVal, altVal)
    if not ns.PlainNum(deVal) or deVal <= 0 then return false end
    local base = (ns.PlainNum(altVal) and altVal > 0) and altVal or 0
    if deVal <= base then return false end
    local pct = Prices.GetDisenchantMinMarginPct()
    if pct <= 0 or base == 0 then return true end
    return (deVal - base) * 100 >= base * pct
end

-- Returns: unitValue (copper), sourceShort, isAH, stale, saleRate, meta
function Prices.Evaluate(itemLink, itemID, refresh)
    local key = itemLink or (itemID and tostring(itemID))
    if not key then return 0, "VND", false, false, nil, nil end
    -- A saved session (or a new auction scan without an event) may have
    -- outlived its valuation. Recheck only the item about to be acted on.
    if refresh then cache[key] = nil end
    local hit = cache[key]
    if hit then
        return hit.value, hit.source, hit.isAH, hit.stale, hit.saleRate, hit.meta
    end

    local db = ns.db and ns.db.prices or {}
    local resolvedID = resolveItemID(itemLink, itemID)
    local meta = getItemInfoSafe(itemLink, resolvedID)
    if not meta then
        -- Wait for async item metadata before pricing, so BoP/Quest/Poor checks are never bypassed
        return 0, "VND", false, false, nil, nil
    end
    local vendor = meta.sellPrice or 0
    local atr = vendor == 0 and auctionatorAPI()
    if atr and type(atr.GetVendorPriceByItemLink) == "function" and itemLink then
        local ok, v = pcall(atr.GetVendorPriceByItemLink, CALLER_ID, itemLink)
        if ok and safeNum(v) then vendor = safeNum(v) end
    end

    -- Permanent user override: always force vendor price (no AH lookup, no big-drop alert)
    if resolvedID and Prices.IsVendorOverride(resolvedID) then
        local res = { value = vendor, source = "VND", isAH = false, stale = false, saleRate = nil, meta = meta }
        cache[key] = res
        return res.value, res.source, res.isAH, res.stale, res.saleRate, meta
    end

    local isBoP = (meta.bindType == 1)
    local isQuest = (meta.bindType == 4)
    local isPoor = (meta.quality == 0)

    -- BoP, Quest and Poor (gray trash) never get Auction House prices
    if isBoP or isQuest or isPoor then
        local val, src = vendor, "VND"
        if isBoP and db.bopUseDisenchant
            and ns.Disenchant and ns.Disenchant.IsEnchanter and ns.Disenchant.IsEnchanter() then
            local deVal, deSrc = Prices.GetDisenchantValue(itemLink, resolvedID, meta)
            if Prices.MeetsDisenchantMargin(deVal, val) then
                val, src = deVal, deSrc
            end
        end
        local res = { value = val, source = src, isAH = false, stale = false, saleRate = nil, meta = meta }
        cache[key] = res
        return res.value, res.source, res.isAH, res.stale, res.saleRate, meta
    end

    local prio = db.priority or DEFAULT_PRIORITY
    local enabled = db.enabled or {}
    local foundVal, foundSrc, isAH, isStale, saleRate

    for i = 1, #prio do
        local srcKey = prio[i]
        if srcKey == "vendor" or enabled[srcKey] ~= false then
            if srcKey == "tsm" then
                local v, st, sr = queryTSM(itemLink, resolvedID, db.tsmSource)
                if v then foundVal, foundSrc, isAH, isStale, saleRate = v, "TSM", true, st, sr; break end
            elseif srcKey == "auctionator" then
                local v, st, sr = queryAuctionator(itemLink, resolvedID, db.staleDays)
                if v then foundVal, foundSrc, isAH, isStale, saleRate = v, "ATR", true, st, sr; break end
            elseif srcKey == "naowh" then
                local v, st, sr = queryNaowh(itemLink, resolvedID, db.staleDays)
                if v then foundVal, foundSrc, isAH, isStale, saleRate = v, "NF", true, st, sr; break end
            elseif srcKey == "goldwright" then
                local v, st, sr = queryGoldwright(itemLink, resolvedID, db.staleDays)
                if v then foundVal, foundSrc, isAH, isStale, saleRate = v, "GW", true, st, sr; break end
            elseif srcKey == "auctioneer" then
                local v, st, sr = queryAuctioneer(itemLink)
                if v then foundVal, foundSrc, isAH, isStale, saleRate = v, "AUC", true, st, sr; break end
            elseif srcKey == "aux" then
                local v, st, sr = queryAux(itemLink, resolvedID, db.staleDays)
                if v then foundVal, foundSrc, isAH, isStale, saleRate = v, "AUX", true, st, sr; break end
            elseif srcKey == "vendor" then
                foundVal, foundSrc, isAH, isStale = vendor, "VND", false, false
                break
            end
        end
    end

    if not foundVal then
        foundVal, foundSrc, isAH, isStale = vendor, "VND", false, false
    end

    local hadFreshAH = (isAH == true) and (not isStale)
    local ahBelowVendor = false

    -- Trash-BoE protection: slow-moving or stale green/blue equippable BoEs fall back to DE (for Enchanters) or Vendor
    local isTrashBoE = isAH and db.protectTrashBoE ~= false
        and (meta.quality == 2 or meta.quality == 3)
        and (meta.classID == 2 or meta.classID == 4)
        and meta.bindType ~= 1 and meta.bindType ~= 4
        and ((ns.PlainNum(saleRate) and saleRate < 0.03) or isStale == true)
    if isTrashBoE then
        local val, src = vendor, "VND"
        if ns.Disenchant and ns.Disenchant.IsEnchanter and ns.Disenchant.IsEnchanter() then
            local deVal, deSrc = Prices.GetDisenchantValue(itemLink, resolvedID, meta)
            if Prices.MeetsDisenchantMargin(deVal, vendor) then
                val, src = deVal, deSrc
            end
        end
        foundVal, foundSrc, isAH = val, src, false
    end

    local isVendorMarginClass = (meta.classID == 2 or meta.classID == 4 or meta.classID == 9
        or (meta.classID == 15 and meta.subClassID == 0))
    local vendorFloor = vendor
    if isVendorMarginClass and vendor > 0 then
        -- Within <= 5% and <= 5s over vendor (after AH cut when enabled): AH listing/deposit isn't worth it
        vendorFloor = vendor + math.min(500, math.floor(vendor * 0.05 + 0.5))
    end

    -- Never value a tradeable item below its guaranteed vendor floor (or within negligible AH margin for gear/recipes/misc-junk)
    if isAH then
        local netAH = db.deductAHCut and math.floor(foundVal * 0.95 + 0.5) or foundVal
        if vendor > 0 and netAH <= vendorFloor then
            if hadFreshAH then ahBelowVendor = true end
            -- A stale low listing cannot authorize a sale, even at the vendor floor.
            foundVal, foundSrc, isAH = vendor, "VND", false
        elseif db.deductAHCut then
            foundVal = netAH
        end
    elseif vendor > foundVal then
        foundVal, foundSrc, isAH, isStale = vendor, "VND", false, false
    end

    local res = {
        value = foundVal,
        source = foundSrc,
        isAH = isAH,
        stale = isStale and true or false,
        saleRate = saleRate,
        ahBelowVendor = ahBelowVendor,
        hasQuote = hadFreshAH,
        meta = meta,
    }
    cache[key] = res
    return res.value, res.source, res.isAH, res.stale, res.saleRate, meta
end

-- Distinguish an explicit vendor decision from a failed lookup.
function Prices.HasQuote(itemLink, itemID)
    local res = cache[itemLink or tostring(itemID)]
    return res and res.hasQuote
end

-- True only when a fresh (non-stale) AH source confirmed the item is worth <= vendor price.
-- Prevents auto-vendoring rare recipes or misc items merely because no AH scan/listing exists.
function Prices.IsConfirmedVendor(itemLink, itemID)
    local key = itemLink or (itemID and tostring(itemID))
    if not key then return false end
    local hit = cache[key]
    if not hit then
        Prices.Evaluate(itemLink, itemID)
        hit = cache[key]
    end
    return hit ~= nil and hit.ahBelowVendor == true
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

ns.On("LOGIN", function()
    registerAuctionatorCallback()
    registerNaowhCallback()
    registerGoldwrightCallback()
    ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
        Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end)
end)
