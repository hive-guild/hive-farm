-- Core.lua: namespace, SavedVariables schema, safe Forever-16001 helpers, event bus and slash commands.
-- Creates only one tiny hidden event driver at load time; all visible UI builds lazily on PLAYER_LOGIN.
local ADDON_NAME, ns = ...

ns.NAME = ADDON_NAME or "HIVEFarm"
ns.TITLE = "HIVE Farm"
ns.VERSION = "1.17.0"
ns.FOREVER_CAP = 5
ns.LOCKOUT_WINDOW = 3600
ns.DEFAULT_MIN_PROFIT_PCT = 5

local floor, abs, max, ceil, huge = math.floor, math.abs, math.max, math.ceil, math.huge
local type, tostring, tonumber, pairs, ipairs = type, tostring, tonumber, pairs, ipairs
local issecret = type(issecretvalue) == "function" and issecretvalue or nil

-- ---------------------------------------------------------------------------
-- Safe Forever-16001 helpers (never crash on secret values or missing APIs)
-- ---------------------------------------------------------------------------
---@secret-guard v is-secret
function ns.IsSecret(v)
    return issecret ~= nil and issecret(v) == true
end

---@secret-guard v accessible
function ns.Plain(v)
    -- Ask first: comparing a secret value, even with nil, is an error for addons.
    return (not issecret or issecret(v) ~= true) and v ~= nil
end

---@secret-guard v accessible
---@type-narrows v number
function ns.PlainNum(v)
    if type(v) ~= "number" or (issecret and issecret(v) == true) then return false end
    return v == v and v > -huge and v < huge
end

---@secret-guard v accessible
---@type-narrows v string
function ns.PlainStr(v)
    return type(v) == "string" and (not issecret or issecret(v) ~= true)
end

function ns.Now()
    local fn = GetServerTime
    if type(fn) == "function" then
        local t = fn()
        if type(t) == "number" and (not issecret or issecret(t) ~= true) and t > 0 and t == t and t < huge then
            return t
        end
    end
    local tf = time
    if type(tf) == "function" then
        local t = tf()
        if type(t) == "number" and (not issecret or issecret(t) ~= true) and t > 0 and t == t and t < huge then
            return t
        end
    end
    return 0
end

-- Names (and sometimes an empty realm) can be identical on a reset alt.
-- Pin the player GUID once at login. Never let a transient or restricted
-- identity read in combat or at logout switch the owner of the bag ledger.
local character, characterName

local function namedCharacter()
    local name = type(UnitName) == "function" and UnitName("player") or "Player"
    local realm = type(GetRealmName) == "function" and GetRealmName() or "Forever"
    if not ns.PlainStr(name) then name = "Player" end
    if not ns.PlainStr(realm) then realm = "Forever" end
    if realm ~= "" then return name .. "-" .. realm, name, true end
    return name, name, false
end

---@return string, string
function ns.CharKey()
    if character then return character, characterName end
    local key, name = namedCharacter()
    return key, name
end

local function bindCharacter()
    local legacy, name, hasRealm = namedCharacter()
    character, characterName = legacy, name
    if type(UnitGUID) ~= "function" then return end
    local ok, guid = pcall(UnitGUID, "player")
    if not ok or not ns.PlainStr(guid) then return end
    if not guid:match("^Player%-%d+%-%x+$") then return end
    character = guid
    ns.legacyCharacter = legacy
    -- A missing realm is ambiguous. Keep those permissions separate and
    -- let the bag scan recognise only exact GUIDs from the old ledger.
    if not hasRealm or legacy:sub(-1) == "-" or name == "Player" or name == "" then return end
    local db, s = ns.db, ns.db.session
    local function move(t)
        if type(t) == "table" and t[legacy] and not t[guid] then t[guid], t[legacy] = t[legacy], nil end
    end
    move(db.activeInstances)
    move(db.parkedRuns)
    move(db.pendingVendor)
    if s then move(s.lootGuids); move(s.combineEquipped); move(s.lootReview); move(s.carried); move(s.upgradeReview); move(s.looters) end
    local function reassign(run)
        if run and run.owner == legacy then
            -- A first name and realm alone cannot prove who earned a guild score.
            run.owner, run.unverifiedOwner = guid, true
        end
    end
    reassign(db.run)
    reassign(db.parkedRuns and db.parkedRuns[guid])
    for _, row in ipairs(db.lockouts) do reassign(row) end
    for _, row in ipairs(db.runHistory) do reassign(row) end
end

local playerClass

---@return string
function ns.PlayerClass()
    if playerClass then return playerClass end
    if type(UnitClass) == "function" then
        local ok, _, cls = pcall(UnitClass, "player")
        if ok and ns.PlainStr(cls) then
            if ns.loggedIn then playerClass = cls end
            return cls
        end
    end
    return "WARRIOR"
end

local upperCache, upperCacheN = {}, 0
function ns.Upper(s)
    if not ns.PlainStr(s) or s == "" then return "" end
    local len = #s
    if len <= 64 then
        local hit = upperCache[s]
        if hit then return hit end
    end
    local out = s:upper()
    if out:find("\195", 1, true) then
        out = out:gsub("ä", "Ä"):gsub("ö", "Ö"):gsub("ü", "Ü")
    end
    if len <= 64 then
        if upperCacheN >= 256 then upperCache, upperCacheN = {}, 0 end
        upperCache[s] = out
        upperCacheN = upperCacheN + 1
    end
    return out
end

local CHAT_PREFIX = "|TInterface\\AddOns\\HIVEFarm\\Media\\Brand\\icon-64:0:0:0:-1|t |cfff02d4bHIVE|r |cffeef0f3Farm|r |cff6e7888·|r "

local function printRaw(msg)
    if not msg then return end
    local frame = _G.DEFAULT_CHAT_FRAME
    if frame and frame.AddMessage then
        frame:AddMessage(tostring(msg))
    end
end

function ns.Print(msg)
    if not msg then return end
    printRaw(CHAT_PREFIX .. tostring(msg))
end

-- ---------------------------------------------------------------------------
-- Formatting (tabular-friendly gold & durations)
-- ---------------------------------------------------------------------------
local TWO_DIGITS = {}
for i = 0, 99 do
    TWO_DIGITS[i] = i < 10 and ("0" .. i) or tostring(i)
end

local cachedThousandsSep
local function thousandsSep()
    if not cachedThousandsSep then
        local loc = type(GetLocale) == "function" and GetLocale() or "enUS"
        cachedThousandsSep = (loc == "deDE") and "." or ","
    end
    return cachedThousandsSep
end

local function formatGroupedInt(n)
    local v = floor(abs(n))
    if v < 1000 then return tostring(v) end
    local sep = thousandsSep()
    if v < 1000000 then
        return ("%d%s%03d"):format(floor(v / 1000), sep, v % 1000)
    end
    if v < 1000000000 then
        return ("%d%s%03d%s%03d"):format(floor(v / 1000000), sep, floor(v / 1000) % 1000, sep, v % 1000)
    end
    local out = ("%d"):format(v)
    while true do
        local nextOut, k = out:gsub("^(-?%d+)(%d%d%d)", "%1" .. sep .. "%2")
        out = nextOut
        if k == 0 then break end
    end
    return out
end

local goldCompactCache, goldCompactN = {}, 0
local goldFullCache, goldFullN = {}, 0
local gphCache, gphCacheN = {}, 0
local durCache, durCacheN = {}, 0
local durHoursCache, durHoursN = {}, 0
local durShortCache, durShortN = {}, 0
local minCache, minCacheN = {}, 0

function ns.FormatGold(copper, compact)
    if not ns.PlainNum(copper) then return "0g" end
    local neg = copper < 0
    local c = floor(abs(copper) + 0.5)
    if c == 0 then
        if compact then return "0g" end
        return neg and "-0c" or "0c"
    end
    local key = neg and -c or c
    if compact then
        local hit = goldCompactCache[key]
        if hit then return hit end
    else
        local hit = goldFullCache[key]
        if hit then return hit end
    end
    local sign = neg and "-" or ""
    local g = floor(c / 10000)
    local s = floor((c % 10000) / 100)
    local k = c % 100
    local out
    if g >= 1000 then
        out = sign .. formatGroupedInt(g) .. "g"
    elseif g >= 100 and compact then
        out = sign .. g .. "g"
    elseif g > 0 then
        out = sign .. g .. "g " .. TWO_DIGITS[s] .. "s"
    elseif s > 0 then
        if compact then
            out = sign .. s .. "s"
        else
            out = sign .. s .. "s " .. TWO_DIGITS[k] .. "c"
        end
    else
        out = sign .. k .. "c"
    end
    if compact then
        if goldCompactN >= 256 then goldCompactCache, goldCompactN = {}, 0 end
        goldCompactCache[key] = out
        goldCompactN = goldCompactN + 1
    else
        if goldFullN >= 256 then goldFullCache, goldFullN = {}, 0 end
        goldFullCache[key] = out
        goldFullN = goldFullN + 1
    end
    return out
end

-- A merchant receipt should match the coin change down to the last copper.
function ns.FormatCoins(copper)
    if not ns.PlainNum(copper) or copper <= 0 then return "0g" end
    if copper < 10000 then return ns.FormatGold(copper) end
    local s = floor(copper / 100) % 100
    local k = floor(copper) % 100
    return formatGroupedInt(floor(copper / 10000)) .. "g " .. TWO_DIGITS[s] .. "s " .. TWO_DIGITS[k] .. "c"
end

-- Calm rate readout for HUD/KPIs: whole gold from 10g/h up (no jittering silver digits), else compact.
function ns.FormatGPH(copper)
    if not ns.PlainNum(copper) then return "0g" end
    local a = abs(copper)
    if a >= 100000 then
        local g = floor(a / 10000 + 0.5)
        local neg = copper < 0
        local key = neg and -g or g
        local hit = gphCache[key]
        if hit then return hit end
        local sign = neg and "-" or ""
        local out = g >= 1000 and (sign .. formatGroupedInt(g) .. "g") or (sign .. g .. "g")
        if gphCacheN >= 256 then gphCache, gphCacheN = {}, 0 end
        gphCache[key] = out
        gphCacheN = gphCacheN + 1
        return out
    end
    return ns.FormatGold(copper, true)
end

-- A goal in whole gold, with the grouping every other amount has.
function ns.FormatGoal(gold)
    return gold >= 1000 and ns.FormatGPH(gold * 10000) or (gold .. "g")
end

function ns.FormatDuration(seconds, showHours)
    if not ns.PlainNum(seconds) or seconds < 0 then seconds = 0 end
    local s = floor(seconds + 0.5)
    if showHours then
        local hit = durHoursCache[s]
        if hit then return hit end
    else
        local hit = durCache[s]
        if hit then return hit end
    end
    local h = floor(s / 3600)
    local m = floor((s % 3600) / 60)
    local sec = s % 60
    local out
    if h > 0 or showHours then
        out = (h < 100 and TWO_DIGITS[h] or tostring(h)) .. ":" .. TWO_DIGITS[m] .. ":" .. TWO_DIGITS[sec]
    else
        out = TWO_DIGITS[m] .. ":" .. TWO_DIGITS[sec]
    end
    if showHours then
        if durHoursN >= 256 then durHoursCache, durHoursN = {}, 0 end
        durHoursCache[s] = out
        durHoursN = durHoursN + 1
    else
        if durCacheN >= 256 then durCache, durCacheN = {}, 0 end
        durCache[s] = out
        durCacheN = durCacheN + 1
    end
    return out
end

function ns.FormatDurationShort(seconds)
    if not ns.PlainNum(seconds) or seconds < 0 then seconds = 0 end
    local a = floor(seconds + 0.5)
    local hit = durShortCache[a]
    if hit then return hit end
    local h = floor(a / 3600)
    local m = floor((a % 3600) / 60)
    local sec = a % 60
    local out = h > 0 and (h .. ":" .. TWO_DIGITS[m] .. ":" .. TWO_DIGITS[sec]) or (m .. ":" .. TWO_DIGITS[sec])
    if durShortN >= 256 then durShortCache, durShortN = {}, 0 end
    durShortCache[a] = out
    durShortN = durShortN + 1
    return out
end

-- Whole minutes for a glance: "48m", "1h 05m".
function ns.FormatMinutes(minutes)
    local hit = minCache[minutes]
    if hit then return hit end
    local out = minutes < 60 and ("%dm"):format(minutes) or (floor(minutes / 60) .. "h " .. TWO_DIGITS[floor(minutes) % 60] .. "m")
    if minCacheN >= 256 then minCache, minCacheN = {}, 0 end
    minCache[minutes] = out
    minCacheN = minCacheN + 1
    return out
end

-- Minutes until the gold goal at the current rate. No answer without a goal,
-- without income, once it is reached, or when it is more than four days away.
function ns.GoalMinutes(total, gph)
    local goal = (tonumber(ns.db.hud.goldGoal) or 0) * 10000
    if goal <= total or gph <= 0 then return end
    local minutes = ceil((goal - total) * 60 / gph)
    return minutes < 6000 and minutes or nil
end

function ns.FormatDelta(deltaSec)
    if not ns.PlainNum(deltaSec) then return "" end
    local a = floor(abs(deltaSec) + 0.5)
    if a == 0 then return "0:00" end
    local sign = deltaSec < 0 and "-" or "+"
    return sign .. ns.FormatDurationShort(a)
end

-- ---------------------------------------------------------------------------
-- Defaults & Account-Wide SavedVariables (HIVEFarmDB)
-- ---------------------------------------------------------------------------
local DEFAULT_PRIORITY = { "tsm", "auctionator", "naowh", "goldwright", "ahdb", "auctioneer", "aux", "bbb", "vendor" }

ns.PricePriority = DEFAULT_PRIORITY

local DEFAULTS = {
    schema = 5,
    tourSeen = false,
    hud = {
        shown = false,
        mode = "compact",        -- "compact" (default) | "micro"
        locked = false,
        scale = 1.0,
        bgAlpha = 0.90,
        frameless = false,
        showSessionTotal = true,
        showSplit = false,       -- earnings split and gold received, also in the tooltip
        showRunTimer = true,
        lockoutDisplay = "auto", -- "auto" | "always" | "off"
        showResetBtn = true,
        showDisenchant = true,
        showBagActions = true,
        dropAlert = true,
        dropAlertGold = 20,
        rareAlert = true,
        rareTone = "chime",
        rareVolume = "normal",
        font = "",
        showLootTicker = true,
        lootSort = "value",      -- "value" | "latest"
        lootLines = 3,
        autoPauseIdle = true,
        autoStart = false,       -- start a fresh session on entering an instance
        goldGoal = 0,
        point = "TOPRIGHT",
        relPoint = "TOPRIGHT",
        x = -36,
        y = -220,
    },
    prices = {
        priority = DEFAULT_PRIORITY,
        enabled = { tsm = true, auctionator = true, naowh = true, goldwright = true, ahdb = true, auctioneer = true, aux = true, bbb = true, vendor = true },
        tsmSource = "DBMinBuyout",
        deductAHCut = true,
        deductRepairs = true,
        deductConsumables = false,
        bopUseDisenchant = true,
        protectTrashBoE = true,
        demonicRuneAsDarkRune = false,
        -- Reuse the saved disenchant setting for both comparisons, including a deliberate 0%.
        deMinMarginPct = ns.DEFAULT_MIN_PROFIT_PCT,
        vendorOverrides = {},
        itemRules = {},
        itemRuleMeta = {},
        minQuality = 0,          -- 0 = Poor (all), 1 = Common, 2 = Uncommon, 3 = Rare
        staleDays = 2,
    },
    minimap = {
        show = true,
        angle = 215,
    },
    session = nil,
    lifetime = nil,
    lockouts = nil,
    lockoutWasCapped = false,
    activeInstances = nil,
    pendingVendor = nil,
    run = nil,
    bestRuns = nil,
    runHistory = nil,
    sessionLog = nil,
}

local function copyValue(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, item in pairs(v) do out[k] = copyValue(item) end
    return out
end
ns.CopyValue = copyValue

local function mergeDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = copyValue(v)
        elseif type(v) == "table" and type(target[k]) == "table" and #v <= 0 then
            mergeDefaults(target[k], v)
        end
    end
end

local function sanitizePriority(list)
    local valid = { tsm = true, auctionator = true, naowh = true, goldwright = true, ahdb = true, auctioneer = true, aux = true, bbb = true, vendor = true }
    local seen, clean = {}, {}
    if type(list) == "table" then
        for _, key in ipairs(list) do
            if valid[key] and not seen[key] then
                seen[key] = true
                clean[#clean + 1] = key
            end
        end
    end
    for _, key in ipairs(DEFAULT_PRIORITY) do
        if not seen[key] then
            if key ~= "vendor" and clean[#clean] == "vendor" then
                -- Insert newly added AH sources before trailing "vendor" fallback
                -- (if user intentionally placed "vendor" higher up, append at end instead)
                table.insert(clean, #clean, key)
            else
                clean[#clean + 1] = key
            end
        end
    end
    return clean
end

function ns.InitDB()
    if type(HIVEFarmDB) ~= "table" then HIVEFarmDB = {} end
    local oldSchema = tonumber(HIVEFarmDB.schema) or 0
    local hadTourSeen = (HIVEFarmDB.tourSeen ~= nil)
    local isExistingInstall = (oldSchema > 0)
        or (type(HIVEFarmDB.hud) == "table")
        or (type(HIVEFarmDB.session) == "table")
        or (type(HIVEFarmDB.lifetime) == "table")
    mergeDefaults(HIVEFarmDB, DEFAULTS)
    -- Existing installations updating to this version keep their HUD state without a misleading first-launch popup
    if isExistingInstall and not hadTourSeen then
        HIVEFarmDB.tourSeen = true
    end
    -- Clean one-time migration from v0.1.0 (schema 1): clear any accidental login bag-scan session
    if oldSchema == 1 then
        HIVEFarmDB.session = nil
        HIVEFarmDB.hud.lockoutDisplay = "auto"
    end
    -- Schema 3: enable AFK/city auto-pause by default once for existing installs (future opt-outs stay respected)
    if (oldSchema > 0 and oldSchema < 3) or (isExistingInstall and oldSchema == 0) then
        HIVEFarmDB.hud.autoPauseIdle = true
    end
    -- Schema 4 (1.4.0): the tile shows the rate and the session's value; the split moved to its tooltip.
    -- Turned off once for existing installs, a later choice stays.
    if isExistingInstall and oldSchema < 4 then
        HIVEFarmDB.hud.showSplit = false
    end
    -- Schema 5 (1.5.0): the loot list is on by default, once for existing installs too. A later choice stays.
    if isExistingInstall and oldSchema < 5 then
        HIVEFarmDB.hud.showLootTicker = true
    end
    HIVEFarmDB.prices.priority = sanitizePriority(HIVEFarmDB.prices.priority)
    -- Schema 6 (1.14.0): Vendor is always the final fallback in the UI. Any source
    -- previously placed below Vendor stays disabled via its own switch instead.
    if isExistingInstall and oldSchema < 6 then
        local prio = HIVEFarmDB.prices.priority
        local vendorIdx
        for i = 1, #prio do
            if prio[i] == "vendor" then vendorIdx = i; break end
        end
        if vendorIdx and vendorIdx < #prio then
            for i = vendorIdx + 1, #prio do
                HIVEFarmDB.prices.enabled[prio[i]] = false
            end
            table.remove(prio, vendorIdx)
            prio[#prio + 1] = "vendor"
        end
    end
    HIVEFarmDB.schema = 6
    HIVEFarmDB.prices.enabled.vendor = true
    if HIVEFarmDB.prices.protectTrashBoE == nil then
        HIVEFarmDB.prices.protectTrashBoE = true
    end
    HIVEFarmDB.prices.demonicRuneAsDarkRune = HIVEFarmDB.prices.demonicRuneAsDarkRune == true
    local margin = tonumber(HIVEFarmDB.prices.deMinMarginPct)
    if not ns.PlainNum(margin) then margin = ns.DEFAULT_MIN_PROFIT_PCT end
    HIVEFarmDB.prices.deMinMarginPct = max(0, math.min(100, floor(margin + 0.5)))
    if type(HIVEFarmDB.prices.vendorOverrides) ~= "table" then
        HIVEFarmDB.prices.vendorOverrides = {}
    end
    if type(HIVEFarmDB.prices.itemRules) ~= "table" then
        HIVEFarmDB.prices.itemRules = {}
    else
        for rk, rec in pairs(HIVEFarmDB.prices.itemRules) do
            if HIVEFarmDB.prices.vendorOverrides[rk] == true
                or type(rec) ~= "table"
                or (rec.mode ~= "market" and rec.mode ~= "vendor" and rec.mode ~= "custom") then
                HIVEFarmDB.prices.itemRules[rk] = nil
            elseif rec.mode == "custom" then
                local c = tonumber(rec.copper)
                if not ns.PlainNum(c) or c < 0 then
                    HIVEFarmDB.prices.itemRules[rk] = nil
                else
                    rec.copper = math.min(9999999999, floor(c + 0.5))
                end
            end
        end
    end
    if type(HIVEFarmDB.prices.itemRuleMeta) ~= "table" then
        HIVEFarmDB.prices.itemRuleMeta = {}
    else
        for rk in pairs(HIVEFarmDB.prices.itemRuleMeta) do
            if HIVEFarmDB.prices.vendorOverrides[rk] ~= true then
                HIVEFarmDB.prices.itemRuleMeta[rk] = nil
            end
        end
    end
    if HIVEFarmDB.hud.mode ~= "compact" and HIVEFarmDB.hud.mode ~= "micro" then
        HIVEFarmDB.hud.mode = "compact"
    end
    local ld = HIVEFarmDB.hud.lockoutDisplay
    if ld ~= "auto" and ld ~= "always" and ld ~= "off" then
        HIVEFarmDB.hud.lockoutDisplay = "auto"
    end
    HIVEFarmDB.hud.scale = max(0.70, math.min(1.50, tonumber(HIVEFarmDB.hud.scale) or 1.0))
    HIVEFarmDB.hud.bgAlpha = max(0.0, math.min(1.0, tonumber(HIVEFarmDB.hud.bgAlpha) or 0.90))
    local dg = tonumber(HIVEFarmDB.hud.dropAlertGold) or 20
    HIVEFarmDB.hud.dropAlertGold = max(1, math.min(10000, floor(dg + 0.5)))
    local hud = HIVEFarmDB.hud
    if not ns.Media.RARE_SOUNDS[hud.rareTone] then hud.rareTone = "chime" end
    if hud.rareVolume ~= "soft" and hud.rareVolume ~= "off" then hud.rareVolume = "normal" end
    if type(HIVEFarmDB.hud.font) ~= "string" or #HIVEFarmDB.hud.font > 128 then
        HIVEFarmDB.hud.font = ""
    end
    local gg = tonumber(HIVEFarmDB.hud.goldGoal) or 0
    HIVEFarmDB.hud.goldGoal = max(0, math.min(100000, floor(gg + 0.5)))
    if type(HIVEFarmDB.lockouts) ~= "table" then HIVEFarmDB.lockouts = {} end
    if type(HIVEFarmDB.activeInstances) ~= "table" then HIVEFarmDB.activeInstances = {} end
    if type(HIVEFarmDB.pendingVendor) ~= "table" then
        HIVEFarmDB.pendingVendor = {}
    else
        for who, saved in pairs(HIVEFarmDB.pendingVendor) do
            if type(saved) ~= "table" or not next(saved) then
                HIVEFarmDB.pendingVendor[who] = nil
            end
        end
    end
    HIVEFarmDB.activeInstance = nil
    HIVEFarmDB.lastResetAt = nil
    HIVEFarmDB.lastResetAtByChar = nil
    if type(HIVEFarmDB.bestRuns) ~= "table" then HIVEFarmDB.bestRuns = {} end
    if type(HIVEFarmDB.runHistory) ~= "table" then HIVEFarmDB.runHistory = {} end
    if type(HIVEFarmDB.sessionLog) ~= "table" then HIVEFarmDB.sessionLog = {} end
    for i = #HIVEFarmDB.sessionLog, 1, -1 do
        local rec = HIVEFarmDB.sessionLog[i]
        if type(rec) ~= "table" or not (ns.PlainNum(rec.at) and ns.PlainNum(rec.elapsed)
            and ns.PlainNum(rec.copper) and ns.PlainNum(rec.confirmed)) then
            table.remove(HIVEFarmDB.sessionLog, i)
        else
            for _, key in ipairs({ "received", "repair", "consumables", "pending", "runs" }) do
                if not ns.PlainNum(rec[key]) then rec[key] = nil end
            end
            if not ns.PlainStr(rec.char) then rec.char = nil end
            local spots = {}
            for _, spot in ipairs(type(rec.spots) == "table" and rec.spots or {}) do
                if type(spot) == "table" and ns.PlainStr(spot.key) and ns.PlainStr(spot.name) and ns.PlainNum(spot.sec) then
                    spots[#spots + 1] = spot
                end
            end
            rec.spots = spots
        end
    end
    if type(HIVEFarmDB.lifetime) ~= "table" then
        HIVEFarmDB.lifetime = {
            elapsed = 0,
            rawCopper = 0,
            vendorCopper = 0,
            ahEstCopper = 0,
            repairCopper = 0,
            consumableCopper = 0,
            zones = {},
        }
    else
        if type(HIVEFarmDB.lifetime.zones) ~= "table" then
            HIVEFarmDB.lifetime.zones = {}
        end
        if not ns.PlainNum(HIVEFarmDB.lifetime.consumableCopper) then
            HIVEFarmDB.lifetime.consumableCopper = 0
        end
    end
    ns.db = HIVEFarmDB
    return ns.db
end

-- ---------------------------------------------------------------------------
-- Simple internal callback bus
-- ---------------------------------------------------------------------------
local listeners = {}
function ns.On(event, fn)
    if not listeners[event] then listeners[event] = {} end
    listeners[event][#listeners[event] + 1] = fn
end

-- Only internal labels, never an exception, payload, item or player name.
-- Keep at most eight counters for this login. No chat or SavedVariables.
local errors, errorKinds = {}, 0
ns.Diagnostics = errors
local function failed(label)
    local count = errors[label]
    if count then
        if count < 99 then errors[label] = count + 1 end
    elseif errorKinds < 8 then
        errorKinds = errorKinds + 1
        errors[label] = 1
    end
end

function ns.Guard(label, fn, ...)
    local ok = pcall(fn, ...)
    if not ok then failed(label) end
    return ok
end

function ns.Emit(event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        if not pcall(list[i], ...) then failed(event) end
    end
end

-- ---------------------------------------------------------------------------
-- WoW event hub (single lightweight driver)
-- ---------------------------------------------------------------------------
local driver
local eventHandlers = {}

function ns.RegisterEvent(event, fn)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        if driver then
            -- A raid casts constantly. Only the player's own spells matter here.
            if event:find("^UNIT_SPELLCAST_") and driver.RegisterUnitEvent then
                pcall(driver.RegisterUnitEvent, driver, event, "player")
            else
                pcall(driver.RegisterEvent, driver, event)
            end
        end
    end
    eventHandlers[event][#eventHandlers[event] + 1] = fn
end

-- Closing a transfer window takes a final inventory while receipts are
-- still blocked. Consumables use that same read for their next baseline.
ns.BagContexts = {
    MERCHANT_SHOW = "MERCHANT_CLOSED", TRADE_SHOW = "TRADE_CLOSED", MAIL_SHOW = "MAIL_CLOSED",
    BANKFRAME_OPENED = "BANKFRAME_CLOSED", AUCTION_HOUSE_SHOW = "AUCTION_HOUSE_CLOSED",
}

local SNAPSHOT_SCOPED_EVENTS = {
    BAG_UPDATE_DELAYED = true,
    PLAYER_ENTERING_WORLD = true,
    MERCHANT_SHOW = true,
}

for _, close in pairs(ns.BagContexts) do SNAPSHOT_SCOPED_EVENTS[close] = true end

local PRICE_SCOPED_EVENTS = {
    BAG_UPDATE_DELAYED = true,
    PLAYER_ENTERING_WORLD = true,
    PLAYER_REGEN_ENABLED = true,
    MERCHANT_SHOW = true,
    CHAT_MSG_LOOT = true,
    ITEM_DATA_LOAD_RESULT = true,
    GET_ITEM_INFO_RECEIVED = true,
}

local function onEvent(_, event, ...)
    if event == "ADDON_LOADED" then
        local loaded = ...
        if loaded == ns.NAME then
            ns.InitDB()
            ns.Emit("DB_READY")
        elseif ns.Prices and ns.Prices.OnAddonLoaded then
            ns.Prices.OnAddonLoaded(loaded)
        end
        if loaded ~= ns.NAME and ns.Media and ns.Media.OnAddonLoaded then
            ns.Media.OnAddonLoaded()
        end
    elseif event == "PLAYER_LOGIN" then
        if not ns.db then ns.InitDB() end
        bindCharacter()
        ns.loggedIn = true
        ns.pendingReload = false
        if type(hooksecurefunc) == "function" then
            pcall(hooksecurefunc, "ReloadUI", function() ns.pendingReload = true end)
            if type(_G.C_UI) == "table" and type(_G.C_UI.Reload) == "function" then
                pcall(hooksecurefunc, _G.C_UI, "Reload", function() ns.pendingReload = true end)
            end
        end
        -- Ordered startup so Tracker reconciles persisted runs BEFORE Lockouts checks current zone
        ns.Emit("LOGIN_DATA")
        ns.Emit("LOGIN")
        ns.Emit("LOGIN_UI")
    end
    local list = eventHandlers[event]
    if list then
        local id = SNAPSHOT_SCOPED_EVENTS[event] and ns.LootIdentity
        local pr = PRICE_SCOPED_EVENTS[event] and ns.Prices
        local idScoped = id and id.BeginSnapshotScope ~= nil
        local prScoped = pr and pr.BeginEventScope ~= nil
        if idScoped then id.BeginSnapshotScope() end
        if prScoped then pr.BeginEventScope() end
        for i = 1, #list do
            if not pcall(list[i], event, ...) then failed(event) end
        end
        if prScoped then pr.EndEventScope() end
        if idScoped then id.EndSnapshotScope() end
    end
end

-- ---------------------------------------------------------------------------
-- Slash commands: /hf and /hivefarm
-- ---------------------------------------------------------------------------
-- The two editors and the slash command share the alert and refresh rules.
function ns.SetGoldGoal(value)
    if not ns.db or not ns.db.hud then return end
    local v = max(0, math.min(100000, floor((tonumber(value) or 0) + 0.5)))
    local prev = ns.db.hud.goldGoal or 0
    if v ~= prev then
        ns.db.hud.goldGoal = v
        if ns.db.session and (v == 0 or v > prev) then ns.db.session.goalAlerted = false end
        ns.Emit("HUD_CHANGED")
    end
    return v
end

function ns.SetDropAlertGold(value)
    if not ns.db or not ns.db.hud then return end
    local n = tonumber(value)
    if not ns.PlainNum(n) or n < 1 then return ns.db.hud.dropAlertGold end
    local v = max(1, math.min(10000, floor(n + 0.5)))
    if v ~= ns.db.hud.dropAlertGold then
        ns.db.hud.dropAlertGold = v
        ns.Emit("HUD_CHANGED")
    end
    return v
end

function ns.SetHudFont(name)
    if not ns.db or not ns.db.hud then return end
    local v = (ns.PlainStr(name) and #name <= 128) and name or ""
    if v ~= ns.db.hud.font then
        ns.db.hud.font = v
        if ns.Media and ns.Media.RefreshHudFonts then ns.Media.RefreshHudFonts(true) end
        ns.Emit("HUD_CHANGED")
    end
    return v
end

function ns.HandleSlash(raw)
    local trimmed = (raw or ""):lower():match("^%s*(.-)%s*$") or ""
    local cmd, arg1, arg2 = trimmed:match("^(%S*)%s*(%S*)%s*(%S*)")
    cmd = cmd or ""
    local L = ns.L or {}
    if cmd == "" or cmd == "options" or cmd == "config" or cmd == "window" then
        if ns.Window and ns.Window.Toggle then ns.Window.Toggle() end
    elseif cmd == "show" then
        if ns.HUD then ns.HUD.SetShown(true) end
    elseif cmd == "hide" then
        if ns.HUD then ns.HUD.SetShown(false) end
    elseif cmd == "toggle" then
        if ns.HUD then ns.HUD.Toggle() end
    elseif cmd == "micro" then
        if ns.HUD then ns.HUD.SetMode("micro") end
    elseif cmd == "compact" then
        if ns.HUD then ns.HUD.SetMode("compact") end
    elseif cmd == "swap" then
        if ns.HUD then ns.HUD.SwapMode() end
    elseif cmd == "start" then
        if ns.Tracker then ns.Tracker.StartSession() end
    elseif cmd == "gold" then
        local st = ns.Tracker.GetStats()
        ns.Print(L.GOLD_SUMMARY:format(ns.FormatCoins(st.receivedCopper), ns.FormatCoins(st.rawCopper), ns.FormatCoins(st.salesCopper)))
        if st.unvaluedSalesCopper > 0 then printRaw("  " .. L.GOLD_EXCLUDED:format(ns.FormatCoins(st.unvaluedSalesCopper))) end
        local rest = ns.FormatCoins(st.unsoldCopper) .. (st.ahEstCopper > 0 and "*" or "")
        printRaw("  " .. L.GOLD_UNSOLD .. " " .. rest .. (st.pendingCount > 0 and " · " .. L.PRICE_PENDING or ""))
    elseif cmd == "goal" then
        local gold = arg1:match("^%d+$") and tonumber(arg1)
        if gold and gold <= 100000 and arg2 == "" then
            ns.SetGoldGoal(gold)
        elseif arg1 ~= "" then
            ns.Print(L.SLASH_GOAL_USAGE)
            return
        end
        local value = ns.db.hud.goldGoal
        ns.Print(L.GOLD_GOAL_LABEL .. " · " .. (value > 0 and ns.FormatGoal(value) or L.GOAL_OFF))
    elseif cmd == "pause" or cmd == "stop" then
        if ns.Tracker then ns.Tracker.PauseSession() end
    elseif cmd == "new" or cmd == "clear" then
        -- Destructive actions still require a deliberate click, even from a macro.
        if ns.Window then ns.Window.RequestNew() end
    elseif cmd == "reset" then
        if ns.Window then
            ns.Window.Show("session")
            ns.Print(L.MSG_CLICK_RESET)
        end
    elseif cmd == "price" or cmd == "prices" then
        local origTrim = (raw or ""):match("^%s*(.-)%s*$") or ""
        local rest = origTrim:match("^%S+%s*(.-)%s*$") or ""
        if rest == "" then
            if ns.Window and ns.Window.ShowItemRules then
                ns.Window.ShowItemRules()
            elseif ns.Window then
                ns.Window.Show("prices")
            end
            return
        end
        local itemLink, tail = rest:match("^(|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[.-%]|h|r)%s*(.-)%s*$")
        if not itemLink then
            itemLink, tail = rest:match("^(|cn[^:]*:|Hitem:[^|]+|h%[.-%]|h|r)%s*(.-)%s*$")
        end
        if not itemLink then
            itemLink, tail = rest:match("^(|Hitem:[^|]+|h%[.-%]|h)%s*(.-)%s*$")
        end
        local itemID
        if itemLink then
            itemID = tonumber(itemLink:match("item:(%d+)"))
        else
            local idStr
            idStr, tail = rest:match("^(%d+)%s*(.-)%s*$")
            itemID = idStr and tonumber(idStr) or nil
        end
        if not itemID or itemID <= 0 or not tail or tail == "" then
            ns.Print(L.SLASH_PRICE_USAGE)
            return
        end
        local itemKey = ns.Tracker and ns.Tracker.ItemKey(itemLink, itemID) or ("item:" .. itemID .. ":0")
        local act = tail:lower()
        local ok, err, label
        if act == "auto" or act == "clear" or act == "reset" or act == "default" then
            ok, err = ns.Tracker.SetItemRule(itemKey, itemID, "auto")
            label = L.RULE_MODE_AUTO
        elseif act == "ah" or act == "market" or act == "markt" then
            ok, err = ns.Tracker.SetItemRule(itemKey, itemID, "market", nil, false, itemLink)
            label = L.RULE_MODE_MARKET
        elseif act == "vendor" or act == "vnd" or act == "haendler" or act == "händler" then
            ok, err = ns.Tracker.SetItemRule(itemKey, itemID, "vendor", nil, false, itemLink)
            label = L.RULE_MODE_VENDOR
        elseif act == "sell" or act == "sale" or act == "verkauf" then
            ok, err = ns.Tracker.SetItemRule(itemKey, itemID, "vendor", nil, true, itemLink)
            label = L.RULE_MODE_SELL
        else
            local copper = ns.Prices.ParseMoney(tail)
            if not copper then
                ns.Print(L.SLASH_PRICE_USAGE)
                return
            end
            ok, err = ns.Tracker.SetItemRule(itemKey, itemID, "custom", copper, false, itemLink)
            label = copper == 0 and L.RULE_MODE_IGNORE or ns.FormatGold(copper, true)
        end
        if not ok then
            local msg = (err == "ambiguous" and L.TIP_RULE_UNCLEAR)
                or (err == "bound" and L.MSG_PRICE_RULE_BOUND)
                or (err == "unsellable" and L.MSG_PRICE_RULE_UNSELLABLE)
                or (err == "loading" and L.MSG_PRICE_RULE_LOADING)
                or L.SLASH_PRICE_USAGE
            ns.Print(msg)
            return
        end
        local meta = ns.Prices.GetItemMeta(itemLink, itemID)
        local display = itemLink or (meta and (meta.link or meta.name)) or (L.RULE_ITEM .. " #" .. itemID)
        ns.Print(L.MSG_PRICE_RULE_SET:format(display, label))
    elseif cmd == "stats" then
        if ns.Window then ns.Window.Show("stats") end
    elseif cmd == "lock" or cmd == "unlock" then
        if ns.db then
            ns.db.hud.locked = (cmd == "lock")
            ns.Emit("HUD_CHANGED")
            ns.Print(ns.db.hud.locked and L.MSG_HUD_LOCKED or L.MSG_HUD_UNLOCKED)
        end
    elseif cmd == "status" then
        local st = ns.Tracker and ns.Tracker.GetStats and ns.Tracker.GetStats() or {}
        local _, lCount, _, nextIn = 0, 0, ns.FOREVER_CAP, nil
        if ns.Lockouts and ns.Lockouts.GetSlots then
            _, lCount, _, nextIn = ns.Lockouts.GetSlots()
        end
        local stateTxt
        if st.running then
            stateTxt = "|cff9ef1c1" .. L.STATUS_ACTIVE .. "|r"
        elseif st.hasData or st.autoPauseReason then
            stateTxt = "|cfff59e24" .. L.PAUSED .. "|r"
        else
            stateTxt = "|cffa2acbb" .. L.READY .. "|r"
        end
        stateTxt = "|cff949dac" .. ns.VERSION .. "|r · " .. stateTxt
        local lockStr = L.LOCKOUTS_LABEL .. " " .. ns.Lockouts.CountText(lCount, nextIn)
        if st.hasData or st.running or st.autoPauseReason then
            local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
            local shownGph = useNet and (st.netGph or st.gph or 0) or (st.gph or 0)
            local shownTot = useNet and (st.net or st.gross or 0) or (st.gross or 0)
            local estStar = st.ahEstCopper > 0 and "*" or ""
            local rate = st.elapsed >= 60 and ("|cffffcf54" .. ns.FormatGPH(shownGph) .. L.GPH_SUFFIX .. estStar .. "|r · ") or ""
            ns.Print(("%s · %s%s%s (%s) · %s"):format(
                stateTxt, rate,
                ns.FormatGold(shownTot, true), estStar,
                ns.FormatDuration(st.elapsed or 0, true),
                lockStr
            ))
        else
            ns.Print(("%s · %s"):format(stateTxt, lockStr))
        end
    elseif cmd == "share" then
        if ns.Tracker and ns.Tracker.ShareSummary then
            local chan, kind = nil, "session"
            if arg1 == "run" then
                kind = "run"
                chan = (arg2 ~= "") and arg2 or nil
            elseif arg1 == "session" then
                kind = "session"
                chan = (arg2 ~= "") and arg2 or nil
            elseif arg1 ~= "" then
                chan = arg1
                if arg2 == "run" then kind = "run" end
            end
            ns.Tracker.ShareSummary(chan, kind)
        end
    elseif cmd == "tour" then
        if ns.Tour and ns.Tour.Show then ns.Tour.Show() end
    elseif cmd == "testdrop" then
        if ns.HUD and ns.HUD.ShowDropAlert then
            local sampleIcon = (_G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" and _G.C_Item.GetItemIconByID(647))
                or "Interface\\Icons\\INV_Sword_19"
            ns.HUD.ShowDropAlert({
                name = L.BIG_DROP_SAMPLE,
                quality = 4,
                icon = sampleIcon,
                qty = 1,
                totalValue = 4150000,
                source = "ATR",
            })
        end
    else
        local swap = ns.db.hud.mode == "micro" and "expand" or "collapse"
        ns.Print(L.SLASH_HELP_HEAD:format(ns.UI.TipIcon(ns.Media.Icon(swap)), ns.UI.TipIcon(ns.Media.Icon("gear"))))
        printRaw("  " .. L.SLASH_HELP_1)
        printRaw("  " .. L.SLASH_HELP_2)
        printRaw("  " .. L.SLASH_HELP_3)
        printRaw("  " .. L.SLASH_HELP_4)
        printRaw("  " .. L.SLASH_PRICE_USAGE)
        printRaw("  " .. L.SLASH_GOAL_USAGE)
        printRaw("  " .. L.SLASH_GOLD)
    end
end

-- Boot driver (safe in test harness where CreateFrame exists)
if type(CreateFrame) == "function" then
    driver = CreateFrame("Frame")
    driver:RegisterEvent("ADDON_LOADED")
    driver:RegisterEvent("PLAYER_LOGIN")
    driver:SetScript("OnEvent", onEvent)
end

SLASH_HIVEFARM1 = "/hf"
SLASH_HIVEFARM2 = "/hivefarm"
if type(SlashCmdList) == "table" then
    SlashCmdList.HIVEFARM = ns.HandleSlash
end
