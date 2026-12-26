-- Optional public v1 API. Never read the broker's database or addon object.
local _, ns = ...
local Broker = {}
ns.BootyBay = Broker
local registered, seen

-- Method lookup itself may run foreign code on the read-only API table.
local function lookup(api, name)
    local version = api.VERSION
    if not ns.PlainNum(version) or version ~= 1 then return end
    return api[name], true
end

local function method(api, name)
    if type(api) ~= "table" or not ns.Plain(api) then return end
    local ok, fn, supported = pcall(lookup, api, name)
    if not ok or not supported or ns.IsSecret(fn) then return end
    if type(fn) == "function" then return fn end
    return nil, fn == nil
end

function Broker.Present()
    local api = _G.BootyBayBrokerAPI
    if ns.IsSecret(api) or api ~= nil then seen = true end
    return seen == true
end

-- A price-only version may already hold item locks. Only an explicit false
-- for a real carried slot grants permission. Never memoize a player's lock.
function Broker.Allows(bag, slot)
    if not Broker.Present() then return true end
    if not ns.PlainNum(bag) or bag < 0 or bag > ns.LootIdentity.LastBag or bag % 1 ~= 0
        or not ns.PlainNum(slot) or slot < 1 or slot % 1 ~= 0 then return false end
    local check = method(_G.BootyBayBrokerAPI, "IsPlayerLocked")
    if not check then return false end
    local ok, locked = pcall(check, bag, slot)
    return ok and ns.Plain(locked) and locked == false
end

local function ready(api)
    local check, absent = method(api, "PricesReady")
    if not check then return absent == true end
    local ok, result = pcall(check)
    return ok and ns.Plain(result) and result == true
end

function Broker.Available()
    local api = _G.BootyBayBrokerAPI
    return method(api, "GetItemPrice") ~= nil and ready(api)
end

function Broker.Price(link, id, staleDays)
    local api = _G.BootyBayBrokerAPI
    local get = method(api, "GetItemPrice")
    if not get or not ready(api) then return end
    -- A missing suffix price must not fall through to a second call by ID.
    if ns.IsSecret(link) or ns.IsSecret(id) then return end
    local ok, copper, source, age = pcall(get, link or id)
    if not ok or not ns.PlainNum(copper) or copper <= 0 or copper % 1 ~= 0
        or not ns.PlainStr(source) or (source ~= "scan" and source ~= "delivered")
        or ns.IsSecret(age) then return end
    if age ~= nil and (not ns.PlainNum(age) or age < 0 or age % 1 ~= 0) then return end
    return copper, source == "scan" and "BBB" or "BBBData", age == nil or age >= (staleDays or 2) * 86400
end

-- A price update is irrelevant after the vendor fallback. Bag locks
-- remain independent of this preference, even with broker prices off.
function Broker.UsesPrices(db)
    if db.enabled and db.enabled.bbb == false then return false end
    for _, key in ipairs(db.priority or ns.PricePriority) do
        if key == "vendor" then return false end
        if key == "bbb" then return true end
    end
    return false
end

local function changed()
    if not ns.loggedIn or not Broker.UsesPrices(ns.db.prices) or not Broker.Available() then return false end
    ns.Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    return true
end

function Broker.Connect(lateLoad)
    if not Broker.Present() then return end
    local api = _G.BootyBayBrokerAPI
    if ns.IsSecret(api) or rawequal(registered, api) then return end
    local register = method(api, "RegisterForPriceUpdate")
    if register then
        local ok, accepted = pcall(register, ns.NAME, changed)
        if ok and ns.Plain(accepted) and accepted == true then registered = api end
    end
    -- A late load can invalidate bag offers even before prices are ready.
    local repriced = changed()
    if lateLoad then
        if repriced then
            ns.BagActions.ScanHudActions()
        else
            ns.Emit("SESSION_ITEMS_CHANGED", "locks")
            ns.Emit("PRICE_SOURCES_CHANGED")
        end
    end
end
