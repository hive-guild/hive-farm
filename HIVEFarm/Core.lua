-- Core.lua: namespace, SavedVariables schema, safe Forever-16001 helpers, event bus and slash commands.
-- Creates only one tiny hidden event driver at load time; all visible UI builds lazily on PLAYER_LOGIN.
local ADDON_NAME, ns = ...

ns.NAME = ADDON_NAME or "HIVEFarm"
ns.TITLE = "HIVE Farm"
ns.VERSION = "1.4.0"
ns.FOREVER_CAP = 5
ns.LOCKOUT_WINDOW = 3600
ns.DEFAULT_MIN_PROFIT_PCT = 5

local floor, abs, max = math.floor, math.abs, math.max

-- ---------------------------------------------------------------------------
-- Safe Forever-16001 helpers (never crash on secret values or missing APIs)
-- ---------------------------------------------------------------------------
---@secret-guard v is-secret
function ns.IsSecret(v)
    if type(issecretvalue) == "function" then
        local ok, res = pcall(issecretvalue, v)
        if ok and res == true then return true end
    end
    return false
end

---@secret-guard v accessible
function ns.Plain(v)
    return not ns.IsSecret(v) and v ~= nil
end

---@secret-guard v accessible
---@type-narrows v number
function ns.PlainNum(v)
    return type(v) == "number" and not ns.IsSecret(v) and v == v and v > -math.huge and v < math.huge
end

---@secret-guard v accessible
---@type-narrows v string
function ns.PlainStr(v)
    return type(v) == "string" and not ns.IsSecret(v)
end

function ns.Now()
    if type(GetServerTime) == "function" then
        local ok, t = pcall(GetServerTime)
        if ok and ns.PlainNum(t) and t > 0 then return t end
    end
    if type(time) == "function" then
        local ok, t = pcall(time)
        if ok and ns.PlainNum(t) and t > 0 then return t end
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
    return name .. "-" .. realm, name
end

---@return string, string
function ns.CharKey()
    if character then return character, characterName end
    return namedCharacter()
end

local function bindCharacter()
    local legacy, name = namedCharacter()
    character, characterName = legacy, name
    if type(UnitGUID) ~= "function" then return end
    local ok, guid = pcall(UnitGUID, "player")
    if not ok or not ns.PlainStr(guid) then return end
    if not guid:match("^Player%-%d+%-%x+$") then return end
    character = guid
    ns.legacyCharacter = legacy
    -- A missing realm is ambiguous. Keep those permissions separate and
    -- let the bag scan recognise only exact GUIDs from the old ledger.
    if legacy:sub(-1) == "-" or name == "Player" or name == "" then return end
    local db, s = ns.db, ns.db.session
    local function move(t)
        if type(t) == "table" and t[legacy] and not t[guid] then t[guid], t[legacy] = t[legacy], nil end
    end
    move(db.activeInstances)
    move(db.parkedRuns)
    move(db.pendingVendor)
    if s then move(s.lootGuids); move(s.combineEquipped); move(s.lootReview); move(s.carried); move(s.upgradeReview); move(s.looters) end
    local function reassign(run)
        if run and run.owner == legacy then run.owner = guid end
    end
    reassign(db.run)
    reassign(db.parkedRuns and db.parkedRuns[guid])
    for _, row in ipairs(db.lockouts) do reassign(row) end
    for _, row in ipairs(db.runHistory) do reassign(row) end
end

---@return string
function ns.PlayerClass()
    if type(UnitClass) == "function" then
        local ok, _, cls = pcall(UnitClass, "player")
        if ok and ns.PlainStr(cls) then return cls end
    end
    return "WARRIOR"
end

function ns.Upper(s)
    if not ns.PlainStr(s) then return "" end
    return s:upper():gsub("ä", "Ä"):gsub("ö", "Ö"):gsub("ü", "Ü")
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
    if v < 1000 then return ("%d"):format(v) end
    local sep = thousandsSep()
    if v < 1000000 then
        return ("%d%s%03d"):format(floor(v / 1000), sep, v % 1000)
    end
    local out = ("%d"):format(v)
    while true do
        local nextOut, k = out:gsub("^(-?%d+)(%d%d%d)", "%1" .. sep .. "%2")
        out = nextOut
        if k == 0 then break end
    end
    return out
end

function ns.FormatGold(copper, compact)
    if not ns.PlainNum(copper) then return "0g" end
    local sign = copper < 0 and "-" or ""
    local c = floor(abs(copper) + 0.5)
    local g = floor(c / 10000)
    local s = floor((c % 10000) / 100)
    local k = c % 100
    if g >= 1000 then
        return ("%s%sg"):format(sign, formatGroupedInt(g))
    elseif g >= 100 and compact then
        return ("%s%dg"):format(sign, g)
    elseif g > 0 then
        return ("%s%dg %02ds"):format(sign, g, s)
    elseif s > 0 then
        if compact then return ("%s%ds"):format(sign, s) end
        return ("%s%ds %02dc"):format(sign, s, k)
    end
    if compact and k == 0 then return "0g" end
    return ("%s%dc"):format(sign, k)
end

-- A merchant receipt should match the coin change down to the last copper.
function ns.FormatCoins(copper)
    if not ns.PlainNum(copper) or copper <= 0 then return "0g" end
    if copper < 10000 then return ns.FormatGold(copper) end
    return ("%sg %02ds %02dc"):format(formatGroupedInt(floor(copper / 10000)), floor(copper / 100) % 100, copper % 100)
end

-- Calm rate readout for HUD/KPIs: whole gold from 10g/h up (no jittering silver digits), else compact.
function ns.FormatGPH(copper)
    if not ns.PlainNum(copper) then return "0g" end
    if abs(copper) >= 100000 then
        local g = floor(abs(copper) / 10000 + 0.5)
        local sign = copper < 0 and "-" or ""
        if g >= 1000 then
            return ("%s%sg"):format(sign, formatGroupedInt(g))
        end
        return ("%s%dg"):format(sign, g)
    end
    return ns.FormatGold(copper, true)
end

-- A goal in whole gold, with the grouping every other amount has.
function ns.FormatGoal(gold)
    return gold >= 1000 and ns.FormatGPH(gold * 10000) or ("%dg"):format(gold)
end

function ns.FormatDuration(seconds, showHours)
    if not ns.PlainNum(seconds) or seconds < 0 then seconds = 0 end
    local s = floor(seconds + 0.5)
    local h = floor(s / 3600)
    local m = floor((s % 3600) / 60)
    local sec = s % 60
    if h > 0 or showHours then
        return ("%02d:%02d:%02d"):format(h, m, sec)
    end
    return ("%02d:%02d"):format(m, sec)
end

function ns.FormatDurationShort(seconds)
    if not ns.PlainNum(seconds) or seconds < 0 then seconds = 0 end
    local a = floor(seconds + 0.5)
    local h = floor(a / 3600)
    local m = floor((a % 3600) / 60)
    local sec = a % 60
    if h > 0 then
        return ("%d:%02d:%02d"):format(h, m, sec)
    end
    return ("%d:%02d"):format(m, sec)
end

-- Whole minutes for a glance: "48m", "1h 05m".
function ns.FormatMinutes(minutes)
    if minutes < 60 then return ("%dm"):format(minutes) end
    return ("%dh %02dm"):format(floor(minutes / 60), minutes % 60)
end

-- Minutes until the gold goal at the current rate. No answer without a goal,
-- without income, once it is reached, or when it is more than four days away.
function ns.GoalMinutes(total, gph)
    local goal = (tonumber(ns.db.hud.goldGoal) or 0) * 10000
    if goal <= total or gph <= 0 then return end
    local minutes = math.ceil((goal - total) * 60 / gph)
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
local DEFAULT_PRIORITY = { "tsm", "auctionator", "naowh", "goldwright", "ahdb", "auctioneer", "aux", "vendor" }

local DEFAULTS = {
    schema = 4,
    tourSeen = false,
    hud = {
        shown = false,
        mode = "compact",        -- "compact" (default) | "micro"
        locked = false,
        scale = 1.0,
        bgAlpha = 0.90,
        frameless = false,
        clickThroughCombat = true,
        showSessionTotal = true,
        showSplit = false,       -- earnings split and gold received, also in the tooltip
        showRunTimer = true,
        lockoutDisplay = "auto", -- "auto" | "always" | "off"
        showResetBtn = true,
        showDisenchant = true,
        showBagActions = true,
        dropAlert = true,
        dropAlertGold = 20,
        showLootTicker = false,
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
        enabled = { tsm = true, auctionator = true, naowh = true, goldwright = true, ahdb = true, auctioneer = true, aux = true, vendor = true },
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
    local valid = { tsm = true, auctionator = true, naowh = true, goldwright = true, ahdb = true, auctioneer = true, aux = true, vendor = true }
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
    HIVEFarmDB.schema = 4
    HIVEFarmDB.prices.priority = sanitizePriority(HIVEFarmDB.prices.priority)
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
    local gg = tonumber(HIVEFarmDB.hud.goldGoal) or 0
    HIVEFarmDB.hud.goldGoal = max(0, math.min(100000, floor(gg + 0.5)))
    if type(HIVEFarmDB.lockouts) ~= "table" then HIVEFarmDB.lockouts = {} end
    if type(HIVEFarmDB.activeInstances) ~= "table" then HIVEFarmDB.activeInstances = {} end
    if type(HIVEFarmDB.pendingVendor) ~= "table" then HIVEFarmDB.pendingVendor = {} end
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

function ns.Emit(event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        pcall(list[i], ...)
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

local function onEvent(_, event, ...)
    if event == "ADDON_LOADED" then
        local loaded = ...
        if loaded == ns.NAME then
            ns.InitDB()
            ns.Emit("DB_READY")
        elseif ns.Prices and ns.Prices.OnAddonLoaded then
            ns.Prices.OnAddonLoaded(loaded)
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
        local id = ns.LootIdentity
        local scoped = id and id.BeginSnapshotScope
            and (event == "BAG_UPDATE_DELAYED" or event == "PLAYER_ENTERING_WORLD" or event == "MERCHANT_SHOW")
        if scoped then id.BeginSnapshotScope() end
        for i = 1, #list do
            pcall(list[i], event, ...)
        end
        if scoped then id.EndSnapshotScope() end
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
        local display = itemLink or (meta and (meta.link or meta.name)) or ("Item #" .. itemID)
        ns.Print((L.MSG_PRICE_RULE_SET or "%s · %s"):format(display, label))
    elseif cmd == "stats" then
        if ns.Window then ns.Window.Show("stats") end
    elseif cmd == "lock" or cmd == "unlock" then
        if ns.db then
            ns.db.hud.locked = (cmd == "lock")
            ns.Emit("HUD_CHANGED")
            ns.Print(ns.db.hud.locked and (L.MSG_HUD_LOCKED or "HUD locked.") or (L.MSG_HUD_UNLOCKED or "HUD unlocked."))
        end
    elseif cmd == "status" then
        local st = ns.Tracker and ns.Tracker.GetStats and ns.Tracker.GetStats() or {}
        local _, lCount, _, nextIn = 0, 0, ns.FOREVER_CAP, nil
        if ns.Lockouts and ns.Lockouts.GetSlots then
            _, lCount, _, nextIn = ns.Lockouts.GetSlots()
        end
        local stateTxt
        if st.running then
            stateTxt = "|cff9ef1c1" .. (L.STATUS_ACTIVE or "Active") .. "|r"
        elseif st.hasData or st.autoPauseReason then
            stateTxt = "|cfff59e24" .. (L.PAUSED or "Paused") .. "|r"
        else
            stateTxt = "|cffa2acbb" .. (L.READY or "Ready") .. "|r"
        end
        stateTxt = "|cff949dac" .. ns.VERSION .. "|r · " .. stateTxt
        local lockStr = L.LOCKOUTS_LABEL .. " " .. ns.Lockouts.CountText(lCount, nextIn)
        if st.hasData or st.running or st.autoPauseReason then
            local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
            local shownGph = useNet and (st.netGph or st.gph or 0) or (st.gph or 0)
            local shownTot = useNet and (st.net or st.gross or 0) or (st.gross or 0)
            ns.Print(("%s · |cffffcf54%s%s|r · %s (%s) · %s"):format(
                stateTxt,
                ns.FormatGPH(shownGph), L.GPH_SUFFIX .. (st.ahEstCopper > 0 and "*" or ""),
                ns.FormatGold(shownTot, true),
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
                name = L.BIG_DROP_SAMPLE or "Destiny",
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
        printRaw("  " .. (L.SLASH_HELP_1 or "|cffffcf54/hf|r window · |cffffcf54/hf show / hide|r HUD · |cffffcf54/hf swap|r style"))
        printRaw("  " .. (L.SLASH_HELP_2 or "|cffffcf54/hf start / pause / new|r session · |cffffcf54/hf status|r summary"))
        printRaw("  " .. (L.SLASH_HELP_3 or "|cffffcf54/hf reset|r instances · |cffffcf54/hf lock / unlock|r position · |cffffcf54/hf tour|r"))
        if L.SLASH_HELP_4 then
            printRaw("  " .. L.SLASH_HELP_4)
        end
        if L.SLASH_PRICE_USAGE then
            printRaw("  " .. L.SLASH_PRICE_USAGE)
        end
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
