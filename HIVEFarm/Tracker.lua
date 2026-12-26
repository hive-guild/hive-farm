-- Tracker.lua: live GPH via CHAT_MSG_LOOT & CHAT_MSG_MONEY (never logs existing bag gear!),
-- explicit Start/Pause with silent persistence across logout/login/char-switch,
-- and instance run timer with personal bests (PB).
local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

local floor, max, min, strbyte = math.floor, math.max, math.min, string.byte

local MIN_PB_SECONDS = 30
local MAX_RECENT = 200
local MAX_RUN_HISTORY = 20

local perf = {
    itemKeys = {}, itemKeyN = 0,
    gearVariants = {}, gearVariantN = 0,
    bonusScratch = {},
    classCache = {}, classN = 0, classFn = nil,
    sorted = {}, sortedSession = nil, sortedDirty = true, latest = {}, latestDirty = true,
    bestRuns = {}, bestDirty = true,
    runHist = {}, histDirty = true,
    statsScratch = {},
    internalEmit = false,
}

local function emitTrackerUpdated()
    perf.internalEmit = true
    ns.Emit("TRACKER_UPDATED")
    perf.internalEmit = false
end

local function clearAutoStart()
    perf.autoStartSession, perf.autoStartInstID, perf.autoStartAt, perf.autoStartAgain = nil, nil, nil, nil
    perf.doorResume, perf.quietExit = nil, nil
end

local freeBagSlots = nil
local lastMoney = nil
local lastRepairEstimate = 0
local pendingRepairAmount = 0
local pendingRepairAt = 0
local lastMerchantSpend
local repairAllQuote, receiptRepairs = 0, 0
local earlyRepair
local inMerchant = false
local repairGraceUntil
local inTrade = false
local inMail = false
local inBank = false
local inAuction = false
local blockPushedUntil = 0
local pendingItemLoads = {}
local pendingStandaloneAlerts = {}
local openLoot, rolls = nil, {}
local pendingMap
local pendingCombine, recentCombine = nil, nil
local pbFlashUntil = 0
local consumableSnap = nil
local lastShareSentAt = -1000
local SHARE_COOLDOWN_SEC = 5

local CONSUMABLE_CLASS = { [0] = true, [5] = true, [6] = true }

-- Known in-bag item-combine recipes that replace farmed components with a higher-value item.
-- Only these recipes are accepted from LOOT_ITEM_CREATED_SELF (ordinary crafting is ignored).
local COMBINE_RECIPES = {
    [9372] = { -- Sul'thraze the Lasher (Zul'Farrak)
        resultID = 9372,
        spellID = 11654,   -- Call of Sul'thraze
        useItemID = 11086, -- Jang'thraze the Protector (must be equipped, 30s equip cooldown)
        equipSlots = { 16, 17 }, -- Main Hand / Off Hand
        minLevel = 45,
        uniqueResult = true,
        swordClasses = true,
        inputs = {
            { id = 9379, qty = 1 },  -- Sang'thraze the Deflector
            { id = 11086, qty = 1 }, -- Jang'thraze the Protector
        },
    },
}
local COMBINE_SPELLS = {
    [11654] = 9372,
}
local COMBINE_USE_ITEMS = {
    [11086] = 9372,
}
local COMBINE_INPUT_ITEMS = {
    [9379] = true,
    [11086] = true,
}

-- Most sessions never see both swords. Index only recipe rows, including
-- filtered drops and character-specific variants. A hit merely permits the
-- full ownership check, never an action on the strength of the index alone.
local combineRows = {}
local function countCombineRow(id, delta)
    if COMBINE_INPUT_ITEMS[id] then
        combineRows[id] = (combineRows[id] or 0) + delta
    end
end

function Tracker.GetSessionCombineRecipes()
    for _, recipe in pairs(COMBINE_RECIPES) do
        local found = true
        for i = 1, #recipe.inputs do
            if (combineRows[recipe.inputs[i].id] or 0) <= 0 then found = false; break end
        end
        if found then return COMBINE_RECIPES end
    end
end

function Tracker.CombineRecipes()
    return COMBINE_RECIPES
end

function Tracker.IsCombineUseItem(itemID)
    return ns.PlainNum(itemID) and COMBINE_USE_ITEMS[itemID] ~= nil
end

function Tracker.IsCombineInput(itemID)
    return COMBINE_INPUT_ITEMS[itemID] == true
end

function Tracker.IsCombineResult(itemID)
    return ns.PlainNum(itemID) and COMBINE_RECIPES[itemID] ~= nil
end

local lootPatterns = nil
local moneyPatterns = nil

-- ---------------------------------------------------------------------------
-- Locale-safe WoW CHAT_MSG_LOOT & CHAT_MSG_MONEY parsers (enUS, deDE, all locales)
-- Supports |cffRRGGBB, Forever 16001 |cnIQ2: links, bare |Hitem: links, and plain [Name].
-- ---------------------------------------------------------------------------
local function extractItemFromCapture(raw)
    if not ns.PlainStr(raw) or raw == "" then return nil, nil end
    local link, idStr = raw:match("(|c[^|]+|Hitem:(%d+)[^|]*|h.-|h|r)")
    if not link then
        link, idStr = raw:match("(|Hitem:(%d+)[^|]*|h.-|h)")
    end
    if link then
        local id = tonumber(idStr)
        if id and id > 0 then
            return link, id
        end
        return nil, nil
    end
    local plainName = raw:match("^%s*%[(.-)%]%s*$")
    if plainName and plainName ~= "" then
        local instFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if type(instFn) == "function" then
            local ok, id = pcall(instFn, plainName)
            if ok and ns.PlainNum(id) and id > 0 then
                return "item:" .. tostring(id), id
            end
        end
    end
    return nil, nil
end

-- Forever gear may carry its random property in field 7 or as a bonus
-- list starting at field 13. Level, spec, drop context and the modifiers
-- after the list can change between the chat link and the bag link.
local BONUS_PATTERN = "^" .. ("[^:]*:"):rep(12) .. "([1-9]%d*):(.*)$"
local function variantKey(body, id)
    local suffix = body:match("^%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]*)")
    local key = "item:" .. id .. ":" .. (suffix and suffix ~= "" and suffix or "0")
    local count, fields = body:match(BONUS_PATTERN)
    if not count then return key end
    local ids, pos, n = perf.bonusScratch, 1, tonumber(count)
    for i = 1, n do
        local bonus, after = fields:match("^(%d+)()", pos)
        if not bonus or (after <= #fields and fields:sub(after, after) ~= ":") then
            for j = 1, i - 1 do ids[j] = nil end
            return key .. ":unknown"
        end
        ids[i], pos = bonus, after + 1
    end
    if n > 1 then table.sort(ids) end
    local out = key .. ":b" .. table.concat(ids, ".", 1, n)
    for i = 1, n do ids[i] = nil end
    return out
end

function Tracker.ItemKey(itemLink, itemID)
    if ns.PlainStr(itemLink) then
        local cached = perf.itemKeys[itemLink]
        if cached ~= nil then return cached end
        local body = itemLink:match("|Hitem:([^|]+)|h") or itemLink:match("^item:([^|]+)$")
        local id = body and body:match("^(%d+)")
        if id then
            local res = variantKey(body, id)
            if perf.itemKeyN >= 512 then perf.itemKeys, perf.itemKeyN = {}, 0 end
            perf.itemKeys[itemLink] = res
            perf.itemKeyN = perf.itemKeyN + 1
            return res
        end
    end
    if ns.PlainNum(itemID) then
        return "item:" .. tostring(itemID) .. ":0"
    end
    return itemLink and tostring(itemLink) or nil
end

-- Auction rules use the exact item variant. Session rows also distinguish
-- characters who looted the same gear: only its owner can disenchant it.
-- Keep the first row's key stable, even if the player later removes it.
local function looterIndex(s, owner)
    if not s.looters then s.looters = {} end
    local index = s.looters[owner]
    if not index then
        index = (s.looterCount or 0) + 1
        s.looterCount, s.looters[owner] = index, index
    end
    return index
end

function Tracker.LootKey(link, id)
    local key = Tracker.ItemKey(link, id)
    local s = ns.db and ns.db.session
    local first = s and s.looters and s.gearOwners and s.gearOwners[key]
    if first then
        -- A bag scan can precede chat. Predict the same index that
        -- rememberLooter will allocate on the first actual receipt.
        local owner = s.looters[ns.CharKey()] or (s.looterCount or 0) + 1
        if owner ~= first then return key .. "@" .. owner end
    end
    return key
end

-- The GUID remains the authority. Names are only for distinguishing
-- visually identical drops when hovering over the loot list.
local function rememberLooterName(s, owner, index)
    if not index or not ns.PlainStr(owner) then return end
    local name = owner
    if owner == ns.CharKey() then name = ns.legacyCharacter or owner end
    if name:match("^Player%-%d+%-%x+$") then
        local parked = ns.db.parkedRuns and ns.db.parkedRuns[owner]
        name = parked and parked.char
    end
    if not name or name == "" then return end
    s.looterNames = s.looterNames or {}
    s.looterNames[index] = name
end

function Tracker.LootCharacter(entry)
    if entry.legacyLoot then return ns.L.LOOT_UNKNOWN_OWNER end
    local index = entry.looter
    if not index then return end
    local s = ns.db.session
    local names = s.looterNames
    local name = names and names[index]
    if not name then return ns.L.LOOT_CHARACTER:format(index) end
    -- A realm can be blank at login, or two old rows can have the same
    -- display name. The session index stays stable across character swaps.
    if name:sub(-1) == "-" then return name:sub(1, -2) .. " (" .. index .. ")" end
    for other, label in pairs(names) do
        if other ~= index and label == name then return name .. " (" .. index .. ")" end
    end
    return name
end

local function rememberLooter(s, entry, owner, canDisenchant)
    local variant = entry.key
    if variant:find("@", 1, true) then variant = Tracker.ItemKey(entry.link, entry.id) end
    if not variant then return end
    local index = looterIndex(s, owner)
    if not s.looterNames or not s.looterNames[index] then rememberLooterName(s, owner, index) end
    if not s.gearOwners then s.gearOwners = {} end
    s.gearOwners[variant] = s.gearOwners[variant] or index
    entry.legacyLoot = nil
    entry.looter, entry.canDisenchant = index, canDisenchant
    if variant ~= entry.key then entry.variantKey = variant end
end

-- Older ledgers may prove who held the item, but not whether a missing
-- auction price meant they could disenchant it. Use existing evidence
-- only for valuation. No new bag permissions are created here.
local function restoreLooters(s)
    if s.looters then return end
    s.looters = {} -- This one-time migration also covers sessions containing only materials.
    local owners = {}
    if not s.lootGuids then
        -- A pre-1.0 run can identify its gear only when the saved visit
        -- agrees and every copy came from that run. This grants no sale.
        local function fromRun(run)
            local who = run and run.owner
            local visit = who and ns.db.activeInstances[who]
            if not visit or not run.loggedOutAt or run.loggedOutAt ~= visit.loggedOutAt
                or run.instanceID ~= visit.instanceID then return end
            for key, count in pairs(run.items or {}) do
                local entry = s.items[key]
                if entry and count == entry.count and entry.canDisenchant ~= nil then
                    if owners[key] == nil then owners[key] = who
                    elseif owners[key] ~= who then owners[key] = false end
                end
            end
        end
        fromRun(ns.db.run)
        for _, run in pairs(ns.db.parkedRuns or {}) do fromRun(run) end
    end
    for who, records in pairs(s.lootGuids or {}) do
        if type(records) == "table" then
            for _, record in pairs(records) do
                local key = type(record) == "table" and record.key
                local entry = key and s.items[key]
                if entry and (entry.quality == 2 or entry.quality == 3 or entry.pendingQualityCheck) then
                    if owners[key] == nil then owners[key] = who
                    elseif owners[key] ~= who then owners[key] = false end
                end
            end
        end
    end
    for key, who in pairs(owners) do
        local entry = s.items[key]
        -- A legacy name without a realm can be shared by two characters.
        -- Leave that row intact for the exact GUID check at bag restore.
        if ns.PlainStr(who) and who ~= "" and who:sub(-1) ~= "-" and entry.key == key
            and Tracker.ItemKey(entry.link, entry.id) == key then
            local canDisenchant = entry.hadDE == true
            if who == ns.CharKey() then canDisenchant = ns.Disenchant.IsEnchanter() end
            rememberLooter(s, entry, who, canDisenchant)
        end
    end
end

local function buildGlobalPattern(fmt, captureLink, captureQty)
    if not ns.PlainStr(fmt) or fmt == "" then return nil, false, nil, nil end
    local qtyFirst, tailLen = false, nil
    if captureLink and captureQty then
        local posS = fmt:find("%%%d+%$s") or fmt:find("%%s")
        local posD, endD = fmt:find("%%%d+%$d")
        if not posD then posD, endD = fmt:find("%%d") end
        if posS and posD and posD < posS then
            qtyFirst = true
        elseif endD and not fmt:find("%%", endD + 1, true) then
            tailLen = #fmt - endD
        end
    end
    local firstPct = fmt:find("%%", 1, true)
    local b1 = (firstPct and firstPct > 1) and strbyte(fmt, 1) or nil
    local s = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    if captureLink then
        s = s:gsub("%%%%%d+%%%$s", "(.+)", 1)
        s = s:gsub("%%%%s", "(.+)", 1)
    end
    if captureQty then
        s = s:gsub("%%%%%d+%%%$d", "(%%d+)", 1)
        s = s:gsub("%%%%d", "(%%d+)", 1)
    end
    return "^" .. s .. "$", qtyFirst, b1, tailLen
end

local function ensureLootPatterns()
    if lootPatterns then return lootPatterns end
    lootPatterns = {}
    local defs = {
        { fmt = LOOT_ITEM_SELF_MULTIPLE,            multi = true,  pushed = false, created = false },
        { fmt = LOOT_ITEM_PUSHED_SELF_MULTIPLE,     multi = true,  pushed = true,  created = false },
        { fmt = LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE, multi = true,  pushed = false, created = false },
        { fmt = LOOT_ITEM_CREATED_SELF_MULTIPLE,    multi = true,  pushed = false, created = true  },
        { fmt = LOOT_ITEM_SELF,                     multi = false, pushed = false, created = false },
        { fmt = LOOT_ITEM_PUSHED_SELF,              multi = false, pushed = true,  created = false },
        { fmt = LOOT_ITEM_BONUS_ROLL_SELF,          multi = false, pushed = false, created = false },
        { fmt = LOOT_ITEM_CREATED_SELF,             multi = false, pushed = false, created = true  },
    }
    local commonB1, hasCommon = nil, true
    for i = 1, #defs do
        local p, qtyFirst, b1, tailLen = buildGlobalPattern(defs[i].fmt, true, defs[i].multi)
        if p then
            if not b1 then
                hasCommon = false
            elseif commonB1 == nil then
                commonB1 = b1
            elseif commonB1 ~= b1 then
                hasCommon = false
            end
            lootPatterns[#lootPatterns + 1] = {
                pat = p,
                multi = defs[i].multi,
                pushed = defs[i].pushed,
                created = defs[i].created,
                qtyFirst = qtyFirst,
                b1 = b1,
                tailLen = tailLen,
            }
        end
    end
    if hasCommon and commonB1 then lootPatterns.commonB1 = commonB1 end
    return lootPatterns
end

local function ensureMoneyPatterns()
    if moneyPatterns then return moneyPatterns end
    local function amtPat(fmt, fallbackWord)
        if ns.PlainStr(fmt) and fmt ~= "" then
            local s = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
            s = s:gsub("%%%%%d+%%%$d", "(%%d+)", 1)
            s = s:gsub("%%%%d", "(%%d+)", 1)
            return s
        end
        return "(%d+)%s*" .. fallbackWord
    end
    moneyPatterns = {
        gold   = amtPat(GOLD_AMOUNT, "Gold"),
        silver = amtPat(SILVER_AMOUNT, "Silber"),
        copper = amtPat(COPPER_AMOUNT, "Kupfer"),
    }
    return moneyPatterns
end

function Tracker.ResetPatterns()
    lootPatterns = nil
    moneyPatterns = nil
end

function Tracker.ParseSelfLoot(msg)
    if not ns.PlainStr(msg) then return nil, nil, nil, false, false end
    local pats = ensureLootPatterns()
    local b1 = strbyte(msg, 1)
    if pats.commonB1 and b1 ~= pats.commonB1 then return nil, nil, nil, false, false end
    local msgLen = #msg
    for i = 1, #pats do
        local entry = pats[i]
        if not entry.b1 or entry.b1 == b1 then
            if entry.multi then
                local skip = false
                if entry.tailLen then
                    local d = strbyte(msg, msgLen - entry.tailLen)
                    if not d or d < 48 or d > 57 then skip = true end
                end
                if not skip then
                    local a, b = msg:match(entry.pat)
                    if a and b then
                        local rawLink, qtyStr = a, b
                        if entry.qtyFirst then rawLink, qtyStr = b, a end
                        local link, id = extractItemFromCapture(rawLink)
                        if link and id then
                            return link, id, tonumber(qtyStr) or 1, entry.pushed, entry.created
                        end
                    end
                end
            else
                local rawLink = msg:match(entry.pat)
                if rawLink then
                    local link, id = extractItemFromCapture(rawLink)
                    if link and id then
                        return link, id, 1, entry.pushed, entry.created
                    end
                end
            end
        end
    end
    return nil, nil, nil, false, false
end

function Tracker.ParseLootMoney(msg)
    if not ns.PlainStr(msg) then return 0 end
    local mp = ensureMoneyPatterns()
    local g = tonumber(msg:match(mp.gold)) or 0
    local s = tonumber(msg:match(mp.silver)) or 0
    local c = tonumber(msg:match(mp.copper)) or 0
    return g * 10000 + s * 100 + c
end

-- ---------------------------------------------------------------------------
-- Session state (starts calmly Ready/Idle until user clicks Start; once running,
-- persists silently across logout, group reset, /reload and char switches)
-- ---------------------------------------------------------------------------
local function getItemClassID(link, itemID)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(fn) ~= "function" then return nil end
    if fn ~= perf.classFn then
        perf.classFn, perf.classCache, perf.classN = fn, {}, 0
    end
    local id = ns.PlainNum(itemID) and itemID or nil
    if id then
        local cached = perf.classCache[id]
        if cached ~= nil then return cached end
    end
    local ok, _, _, _, _, _, classID = pcall(fn, link or itemID)
    if ok and ns.PlainNum(classID) then
        if id then
            if perf.classN >= 512 then perf.classCache, perf.classN = {}, 0 end
            perf.classCache[id] = classID
            perf.classN = perf.classN + 1
        end
        return classID
    end
    return nil
end

-- A name or truncated hyperlink identifies the base item only. Equipment
-- needs both the suffix field and a complete bonus list before a rule or
-- a bag action can refer to this variant.
local GEAR_FIELDS = "^(%d+):" .. ("[^:]*:"):rep(5) .. "([^:]*):" .. ("[^:]*:"):rep(5) .. "([^:]*)"
function Tracker.HasGearVariant(link)
    if not ns.PlainStr(link) then return false end
    local cached = perf.gearVariants[link]
    if cached ~= nil then return cached end
    local res = false
    local body = link:match("|Hitem:([^|]+)|h")
    if body then
        local id, suffix, count = body:match(GEAR_FIELDS)
        if id and (suffix == "" or suffix:match("^%-?%d+$")) then
            if count == "" or count == "0" then
                res = true
            elseif count:match("^[1-9]%d*$") ~= nil then
                res = variantKey(body, id):find(":b", 1, true) ~= nil
            end
        end
    end
    if perf.gearVariantN >= 512 then perf.gearVariants, perf.gearVariantN = {}, 0 end
    perf.gearVariants[link] = res
    perf.gearVariantN = perf.gearVariantN + 1
    return res
end

local function checkRuleVariant(entry, link, meta)
    if entry.ambiguousVariant then return end
    local class = meta and meta.classID
    if class and class ~= 2 and class ~= 4 then return end
    if Tracker.HasGearVariant(link) then return end
    class = class or getItemClassID(link, entry.id)
    if not class or class == 2 or class == 4 then entry.ambiguousVariant = true end
end

local function needsLooter(meta, link, id)
    if meta and meta.quality ~= 2 and meta.quality ~= 3 then return false end
    local class = meta and meta.classID or getItemClassID(link, id)
    return class == nil or class == 2 or class == 4
end

-- 0.9.7 indexed gear by suffix alone. Keep run, spot and recent-loot
-- references intact when a row gains its bonus list or is set aside.
local function moveLegacyRow(s, entry, dest)
    local key = entry.key
    local function move(t)
        if t and t[key] ~= nil then t[dest], t[key] = t[key], nil end
    end
    local function moveRun(run)
        move(run.items)
        move(run.sold)
    end
    move(s.items)
    move(s.skipDE)
    move(s.statsTrim and s.statsTrim.zoneItems)
    if ns.db.run then moveRun(ns.db.run) end
    for _, run in pairs(ns.db.parkedRuns or {}) do moveRun(run) end
    for _, row in ipairs(s.recent) do if row.key == key then row.key = dest end end
    -- Earlier manual review candidates cannot claim a later receipt.
    for _, review in pairs(s.lootReview or {}) do
        for guid, candidate in pairs(review) do
            if candidate == key then review[guid] = nil end
        end
    end
    entry.key = dest
    perf.sortedDirty = true
end

local function upgradeLegacyGear(s)
    if s.looters or s.lootGuids or not next(s.items) then return end
    local changed = {}
    for key, entry in pairs(s.items) do
        local exact = Tracker.ItemKey(entry.link, entry.id)
        local bonus = exact and type(key) == "string" and exact:sub(1, #key + 1) == key .. ":"
        local gear = entry.quality == 2 or entry.quality == 3 or entry.pendingQualityCheck
        if type(key) == "string" and entry.key == key and (bonus or (gear and needsLooter(nil, entry.link, entry.id))) then
            entry.legacyLoot = true
            -- A combined row kept only its first link. Even a plain
            -- first copy could have hidden a different bonus on the next.
            local single = (entry.count or 0) == 1
            if not single and (bonus or key:match(":0$")) then entry.ambiguousVariant = true end
            -- A known owner cannot disambiguate a combined row. Free
            -- the exact key for a new receipt before restoring owners.
            if entry.ambiguousVariant then
                changed[key] = key .. "@legacy"
            elseif bonus and not s.items[exact] then
                changed[key] = exact
            end
        end
    end
    for key, dest in pairs(changed) do moveLegacyRow(s, s.items[key], dest) end
end

-- The chat link carries the name even while the client still has to load the item.
local function linkName(link)
    return ns.PlainStr(link) and link:match("|h%[([^|%]]+)%]|h") or nil
end

local function rememberPriceData(s, entry, meta)
    if not meta then
        if entry.id then
            entry.pendingRevalue = true
            pendingItemLoads[entry.id] = true
        end
        return
    end
    entry.pendingRevalue = nil
    if meta.saleDataReady then entry.vendorPrice = meta.sellPrice end
    if meta.classID and meta.classID ~= 2 and meta.classID ~= 4 then
        entry.legacyLoot, entry.ambiguousVariant = nil, nil
    end
    if not entry.looter or entry.variantKey or needsLooter(meta, entry.link, entry.id) then return end
    -- If even instant metadata was missing at loot time, the item might
    -- have been gear. Don't split ordinary cloth or clams by character.
    -- Never invalidate a second row that already has its own receipts.
    for i = 1, s.looterCount or 0 do
        if s.items[entry.key .. "@" .. i] then return end
    end
    if s.gearOwners then s.gearOwners[entry.key] = nil end
    entry.looter, entry.canDisenchant = nil, nil
end

local function addConsumableSlot(snap, info, sales, guid, bag, slot, row)
    local readable
    if row and row.readable ~= nil then
        readable = row.readable
    else
        readable = ns.LootIdentity.Readable(info)
    end
    if not readable or info.itemID <= 0 then return false end
    local hasLoot = (row and row.hasLoot ~= nil) and row.hasLoot or info.hasLoot
    if hasLoot then return true end
    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
    local cid = getItemClassID(link, info.itemID)
    if not cid then return false end
    if CONSUMABLE_CLASS[cid] then
        local id, stack = info.itemID, info.stackCount
        local isBound = (row and row.bound ~= nil) and row.bound or info.isBound
        local rec = snap[id]
        if not rec then
            rec = { id = id, link = link, count = stack, isBound = isBound and true or false }
            snap[id] = rec
        else
            rec.count = rec.count + stack
            if link and not rec.link then rec.link = link end
            if isBound then rec.isBound = true end
        end
        -- Cost tracking normally needs only totals. Record individual
        -- stacks only for outstanding merchant clicks.
        if sales then
            guid = guid or ns.LootIdentity.GUID(bag, slot)
            if not guid then
                rec.unknown = true
            elseif sales[guid] then
                rec.sales = rec.sales or {}
                rec.sales[guid] = stack
            end
        end
    end
    return true
end

-- Keep the last count on an incomplete scan (nil). A complete empty
-- table confirms that even the last potion is gone.
local function scanConsumables()
    local snap = {}
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function" then return end
    local idMod, sales = ns.LootIdentity, ns.BagActions.GetPendingSales()
    if idMod.IsSnapshotFresh() then
        for guid, row in pairs(idMod.BagRows()) do
            if not idMod.IsRowFresh(row) or not addConsumableSlot(snap, row.info, sales, guid, nil, nil, row) then return end
        end
        return snap
    end
    for bag = 0, idMod.LastBag do
        local okN, numSlots = pcall(idMod.BagSize, bag)
        if not okN or not numSlots then return end
        if numSlots > 0 then
            local empty = 0
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if not okI or ns.IsSecret(info) then return end
                if not info then empty = empty + 1
                elseif not addConsumableSlot(snap, info, sales, nil, bag, slot) then return end
            end
            local ok, free = pcall(C_Container.GetContainerNumFreeSlots, bag)
            if not ok or not ns.PlainNum(free) or free ~= empty then return end
        end
    end
    return snap
end

function Tracker.SnapshotConsumables()
    local db = ns.db
    consumableSnap = db and db.prices.deductConsumables and db.session and db.session.running and scanConsumables() or nil
end

local function newSession(startRunning, now)
    local t = now or ns.Now()
    return {
        running = startRunning and true or false,
        autoPauseReason = nil,
        elapsed = 0,
        resumedAt = startRunning and t or nil,
        startedAt = startRunning and t or nil,
        rawCopper = 0,
        salesCopper = 0,
        valuedSalesCopper = 0,
        itemCopper = 0,
        vendorCopper = 0,
        ahEstCopper = 0,
        demonicRuneCount = 0,
        demonicRuneCopper = 0,
        pendingCount = 0,
        repairCopper = 0,
        consumableCopper = 0,
        goalAlerted = false,
        goalAlertedGold = 0,
        items = {},
        looters = {},
        recent = {},
        zoneRaw = {},
        zoneNames = {},
        zoneElapsed = {},
        activeZoneKey = nil,
        activeZoneSince = nil,
        skipDE = {},
        runsCompleted = 0,
    }
end

local validatedSession

local function ensureSession()
    local db = ns.db
    if db and db.session and db.session == validatedSession then
        return validatedSession
    end
    if not db then
        ns.InitDB()
        db = ns.db
    end
    if type(db.session) ~= "table" then
        db.session = newSession(false)
    end
    local s = db.session
    if type(s.items) ~= "table" then s.items = {} end
    if type(s.recent) ~= "table" then s.recent = {} end
    if type(s.zoneRaw) ~= "table" then s.zoneRaw = {} end
    if type(s.zoneNames) ~= "table" then s.zoneNames = {} end
    if type(s.zoneElapsed) ~= "table" then s.zoneElapsed = {} end
    if not ns.PlainNum(s.elapsed) then s.elapsed = 0 end
    if not ns.PlainNum(s.rawCopper) then s.rawCopper = 0 end
    -- Older sessions know the paid amounts on their loot rows only. Migrate
    -- once, never treating a vendor *price* as money that changed hands.
    if not ns.PlainNum(s.salesCopper) or s.salesCopper < 0 then
        s.salesCopper = 0
        for _, entry in pairs(s.items) do
            if ns.PlainNum(entry.soldCopper) and entry.soldCopper > 0 and (entry.soldCount or 0) > 0 then
                s.salesCopper = s.salesCopper + entry.soldCopper
            end
        end
    end
    if not ns.PlainNum(s.itemCopper) then s.itemCopper = 0 end
    if not ns.PlainNum(s.repairCopper) then s.repairCopper = 0 end
    if not ns.PlainNum(s.consumableCopper) then s.consumableCopper = 0 end
    if s.resumedAt ~= nil and not ns.PlainNum(s.resumedAt) then s.resumedAt = nil end
    if s.running == nil then s.running = false end
    validatedSession = s
    return s
end

local function ensureLifetime()
    if not ns.db then ns.InitDB() end
    if type(ns.db.lifetime) ~= "table" then
        ns.db.lifetime = {
            elapsed = 0,
            rawCopper = 0,
            vendorCopper = 0,
            ahEstCopper = 0,
            repairCopper = 0,
            consumableCopper = 0,
            zones = {},
        }
    end
    local lt = ns.db.lifetime
    if type(lt.zones) ~= "table" then lt.zones = {} end
    if not ns.PlainNum(lt.consumableCopper) then lt.consumableCopper = 0 end
    return lt
end

local isInFarmInstance = ns.Lockouts.InFarmInstance

local function currentFarmZone()
    local inFarm = isInFarmInstance()
    if inFarm ~= nil then
        if inFarm then
            local instName, instID
            local fn = GetInstanceInfo
            if type(fn) == "function" then
                local n, _, _, _, _, _, _, id = fn()
                if ns.PlainStr(n) and n ~= "" then instName = n end
                if ns.PlainNum(id) and id > 0 then instID = id end
            end
            if not instID then return end
            if instID ~= perf.zoneInstID then
                perf.zoneInstID = instID
                perf.zoneInstKey = "inst:" .. instID
            end
            return perf.zoneInstKey, instName or "Instance", true
        end
    else
        local inst = ns.Lockouts and ns.Lockouts.GetCurrentInstance and ns.Lockouts.GetCurrentInstance()
        if inst then
            local idKey = (ns.PlainNum(inst.instanceID) and inst.instanceID > 0)
                and tostring(inst.instanceID) or tostring(inst.name or "instance")
            return "inst:" .. idKey, inst.name or "Instance", true
        end
    end
    local zName
    local fnReal = GetRealZoneText
    if type(fnReal) == "function" then
        local z = fnReal()
        if ns.PlainStr(z) and z ~= "" then zName = z end
    end
    if not zName then
        local fnZone = GetZoneText
        if type(fnZone) == "function" then
            local z = fnZone()
            if ns.PlainStr(z) and z ~= "" then zName = z end
        end
    end
    zName = zName or "Open World"
    if zName ~= perf.zoneWorldRaw then
        perf.zoneWorldRaw = zName
        perf.zoneWorldKey = "world:" .. zName
    end
    return perf.zoneWorldKey, zName, false
end

local function recordZoneMeta(s, zk, zName, isInst)
    if not zk then return end
    if type(s.zoneNames) ~= "table" then s.zoneNames = {} end
    local rec = s.zoneNames[zk]
    if not rec then
        s.zoneNames[zk] = { name = zName or zk, isInstance = isInst and true or false }
    elseif zName and zName ~= "" then
        rec.name = zName
        if isInst then rec.isInstance = true end
    end
end

local function flushActiveZoneTime(s, now)
    if type(s) ~= "table" then return end
    local t = now or ns.Now()
    if s.running and s.activeZoneKey and ns.PlainNum(s.activeZoneSince) and t >= s.activeZoneSince then
        local dt = t - s.activeZoneSince
        if dt > 0 then
            if type(s.zoneElapsed) ~= "table" then s.zoneElapsed = {} end
            s.zoneElapsed[s.activeZoneKey] = (s.zoneElapsed[s.activeZoneKey] or 0) + dt
        end
    end
    s.activeZoneSince = nil
    s.activeZoneKey = nil
end

local function switchActiveZone(s, now, zk, zName, zInst)
    if type(s) ~= "table" then return end
    local t = now or ns.Now()
    flushActiveZoneTime(s, t)
    -- ResolveMap owns the interval from the first uncertain activity,
    -- including any start or resume before the map has settled.
    if not s.running or pendingMap or (Tracker.waitingForMap and ns.Lockouts.GetCurrentInstance()) then return end
    if not zk then zk, zName, zInst = currentFarmZone() end
    recordZoneMeta(s, zk, zName, zInst)
    s.activeZoneKey = zk
    s.activeZoneSince = t
end

-- A quiet reload can resume a saved run without emitting a new entry
-- event. The spot may still be missing if the first map ID was zero.
function Tracker.ResumeSpot(id, name, now)
    local s = ns.db.session
    if s.running and not s.activeZoneKey then
        switchActiveZone(s, now, "inst:" .. id, name, true)
    end
end

-- Keep only unpriced drops across snapshot boundaries. Resolved prices never change afterwards.
local function deferPrice(dst, entry, count, zoneKey)
    if not dst.pendingItems then dst.pendingItems = {} end
    dst.pendingItems[#dst.pendingItems + 1] = {
        id = entry.id, key = entry.key, link = entry.link, count = count, zoneKey = zoneKey,
        canDisenchant = entry.canDisenchant, ambiguousVariant = entry.ambiguousVariant,
        minQuality = ns.db.prices.minQuality or 0, forcedVendor = entry.forcedVendor,
    }
    if entry.id then pendingItemLoads[entry.id] = true end
end

-- Historical loot stays in the list. Only copies still held by the player
-- can acquire a different market value on the next scan.
local function splitValue(entry, count, sold, paid)
    sold = sold or 0
    local taken = min(count, sold)
    local fixed = taken > 0 and floor(paid * taken / sold + 0.5) or 0
    local floating = (entry.unitValue or 0) * (count - taken)
    if entry.source == "VND" then return fixed + floating, 0, fixed end
    return fixed, floating, fixed
end

local function ensureZoneRec(dst, s, zk)
    local z = dst.zones[zk]
    if not z then
        local meta = s.zoneNames and s.zoneNames[zk]
        local fallbackName = (zk:sub(1, 5) == "inst:" and zk:sub(6))
            or (zk:sub(1, 6) == "world:" and zk:sub(7)) or zk
        z = {
            key = zk,
            name = (meta and meta.name) or fallbackName,
            isInstance = (meta and meta.isInstance) or (zk:sub(1, 5) == "inst:"),
            rawCopper = 0,
            vendorCopper = 0,
            ahEstCopper = 0,
            runs = 0,
            elapsed = 0,
            runSec = 0,
        }
        dst.zones[zk] = z
    elseif s.zoneNames and s.zoneNames[zk] and s.zoneNames[zk].name then
        z.name = s.zoneNames[zk].name
    end
    return z
end

local function addAccumulatedItems(dst, s, archive, entry, count, zoneKey)
    if count <= 0 then return end
    local z = zoneKey and ensureZoneRec(dst, s, zoneKey)
    if entry.pendingQualityCheck then
        dst.pendingCount = (dst.pendingCount or 0) + count
        if archive then deferPrice(dst, entry, count, zoneKey) end
        return
    end
    local sale = entry.soldByZone and entry.soldByZone[zoneKey or "__none__"]
    local fixed, estimate = splitValue(entry, count, sale and sale.count, sale and sale.copper)
    dst.vendorCopper, dst.ahEstCopper = dst.vendorCopper + fixed, dst.ahEstCopper + estimate
    if z then z.vendorCopper, z.ahEstCopper = z.vendorCopper + fixed, z.ahEstCopper + estimate end
end

local function accumulateSessionInto(dst, s, now, archive)
    if type(s) ~= "table" then return end
    local trim = type(s.statsTrim) == "table" and s.statsTrim or nil
    local resumed = s.resumedAt
    local live = (s.running and type(resumed) == "number" and now >= resumed) and (now - resumed) or 0
    local el = max(0, (s.elapsed or 0) + live - (trim and trim.elapsed or 0))
    dst.elapsed = (dst.elapsed or 0) + el
    dst.rawCopper = (dst.rawCopper or 0) + max(0, (s.rawCopper or 0) - (trim and trim.rawCopper or 0))
    dst.repairCopper = (dst.repairCopper or 0) + max(0, (s.repairCopper or 0) - (trim and trim.repairCopper or 0))
    dst.consumableCopper = (dst.consumableCopper or 0) + max(0, (s.consumableCopper or 0) - (trim and trim.consumableCopper or 0))

    local tZoneEl = trim and trim.zoneElapsed
    local activeSince = s.activeZoneSince
    local activeKey = (s.running and s.activeZoneKey and type(activeSince) == "number" and now >= activeSince)
        and s.activeZoneKey or nil
    local activeDt = activeKey and (now - activeSince) or 0
    local seenActive = false
    if type(s.zoneElapsed) == "table" then
        for zk, sec in pairs(s.zoneElapsed) do
            if type(sec) == "number" then
                local tot = sec + ((zk == activeKey) and activeDt or 0)
                if zk == activeKey then seenActive = true end
                local netSec = max(0, tot - (tZoneEl and tZoneEl[zk] or 0))
                if netSec > 0 then
                    local z = ensureZoneRec(dst, s, zk)
                    z.elapsed = (z.elapsed or 0) + netSec
                end
            end
        end
    end
    if activeKey and not seenActive and activeDt > 0 then
        local netSec = max(0, activeDt - (tZoneEl and tZoneEl[activeKey] or 0))
        if netSec > 0 then
            local z = ensureZoneRec(dst, s, activeKey)
            z.elapsed = (z.elapsed or 0) + netSec
        end
    end

    local tZoneRaw = trim and trim.zoneRaw
    if type(s.zoneRaw) == "table" then
        for zk, amt in pairs(s.zoneRaw) do
            if type(amt) == "number" and amt > 0 then
                local netAmt = max(0, amt - (tZoneRaw and tZoneRaw[zk] or 0))
                if netAmt > 0 then
                    local z = ensureZoneRec(dst, s, zk)
                    z.rawCopper = z.rawCopper + netAmt
                end
            end
        end
    end

    local tZoneItems = trim and trim.zoneItems
    if type(s.items) == "table" then
        for itemKey, entry in pairs(s.items) do
            local itTrim = tZoneItems and tZoneItems[itemKey]
            -- An empty map means all remaining copies have unknown origin.
            -- Only legacy entries without a map use the first drop's zone.
            if type(entry.zoneCounts) == "table" then
                local sumZones = 0
                for zk, cnt in pairs(entry.zoneCounts) do
                    if type(cnt) == "number" and cnt > 0 then
                        sumZones = sumZones + cnt
                        addAccumulatedItems(dst, s, archive, entry, cnt - (itTrim and itTrim[zk] or 0), zk)
                    end
                end
                local unzoned = max(0, (entry.count or 0) - sumZones)
                addAccumulatedItems(dst, s, archive, entry, unzoned - (itTrim and itTrim["__none__"] or 0))
            else
                local zk = entry.zoneKey or "__none__"
                local cnt = entry.count or 0
                addAccumulatedItems(dst, s, archive, entry, cnt - (itTrim and itTrim[zk] or 0), entry.zoneKey)
            end
        end
    end
end

local function commitSessionToLifetime(s, now)
    if type(s) ~= "table" then return end
    local live = (s.running and ns.PlainNum(s.resumedAt) and now >= s.resumedAt) and (now - s.resumedAt) or 0
    local el = (s.elapsed or 0) + live
    local gross = (s.rawCopper or 0) + (s.itemCopper or 0)
    if el <= 0 and gross <= 0 and (s.pendingCount or 0) == 0 and (s.repairCopper or 0) <= 0 and (s.consumableCopper or 0) <= 0 then return end
    accumulateSessionInto(ensureLifetime(), s, now, true)
end

local function meetsQualityFilter(itemID, quality, minQ)
    if (quality or 0) >= (minQ or 0) then return true end
    return ns.Prices and ns.Prices.IsDemonicRuneProxy and ns.Prices.IsDemonicRuneProxy(itemID)
end

local function demonicRunePart(entry, est)
    if entry.id == ns.Prices.DEMONIC_RUNE_ID and not entry.pendingQualityCheck
        and not entry.forcedVendor and not ns.Prices.GetEntryRule(entry)
        and entry.source and entry.source ~= "VND" and entry.source ~= "CUSTOM" and est > 0 then
        local count = math.max(0, (entry.count or 0) - (entry.soldCount or 0))
        if count > 0 then return count, est end
    end
    return 0, 0
end

local function recomputeItemTotal(s)
    local vendor, estimate, pending, runeCount, runeCopper = 0, 0, 0, 0, 0
    local valuedSales = 0
    for _, entry in pairs(s.items) do
        if entry.pendingQualityCheck then
            pending = pending + (entry.count or 0)
        else
            local fixed, est, received = splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
            entry.totalValue = fixed + est
            vendor, estimate = vendor + fixed, estimate + est
            -- Only these sales are part of the current valuation. Removing
            -- a row or filtering out grey drops can't undo an actual receipt.
            valuedSales = valuedSales + received
            local rc, rv = demonicRunePart(entry, est)
            runeCount, runeCopper = runeCount + rc, runeCopper + rv
        end
    end
    if ns.db.run then ns.db.run.liveItems = nil end
    if ns.db.parkedRuns then
        for _, run in pairs(ns.db.parkedRuns) do run.liveItems = nil end
    end
    s.itemCopper = vendor + estimate
    s.valuedSalesCopper = valuedSales
    s.vendorCopper, s.ahEstCopper, s.pendingCount = vendor, estimate, pending
    s.demonicRuneCount, s.demonicRuneCopper = runeCount, runeCopper
end

-- ---------------------------------------------------------------------------
-- Regular free bag slots (for quiet <= 6 slots warning; excludes quivers/soul bags)
-- ---------------------------------------------------------------------------
function Tracker.RefreshBagSpace()
    local prev = freeBagSlots
    local idMod = ns.LootIdentity
    if idMod and idMod.IsSnapshotFresh and idMod.IsSnapshotFresh() and idMod.RegularFreeSlots then
        local free, total = idMod.RegularFreeSlots()
        if free ~= nil then
            freeBagSlots = (total and total > 0) and free or nil
            return prev ~= freeBagSlots
        end
    end
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function" then
        freeBagSlots = nil
        return prev ~= freeBagSlots
    end
    local free, sawBag = 0, false
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    local getSlots = C_Container.GetContainerNumSlots
    local getFree = type(C_Container.GetContainerNumFreeSlots) == "function" and C_Container.GetContainerNumFreeSlots or nil
    for bag = 0, maxBag do
        local okN, numSlots = pcall(getSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            local bagType = 0
            local okF, freeCount, bType = false, nil
            if getFree then
                okF, freeCount, bType = pcall(getFree, bag)
                if okF and ns.PlainNum(bType) then bagType = bType end
            end
            if bagType == 0 then
                sawBag = true
                if okF and ns.PlainNum(freeCount) then
                    free = free + freeCount
                else
                    local occ = 0
                    for slot = 1, numSlots do
                        local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                        if okI and type(info) == "table" and ns.PlainNum(info.itemID) then
                            occ = occ + 1
                        end
                    end
                    free = free + max(0, numSlots - occ)
                end
            end
        end
    end
    freeBagSlots = sawBag and free or nil
    return prev ~= freeBagSlots
end

function Tracker.GetFreeBagSlots()
    return freeBagSlots
end

-- ---------------------------------------------------------------------------
-- Session controls: Start / Pause / Resume / Reset
-- ---------------------------------------------------------------------------
local function pauseActiveRunForSession(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    local t = now or ns.Now()
    if ns.PlainNum(r.resumedAt) and t >= r.resumedAt then
        r.elapsed = (r.elapsed or 0) + (t - r.resumedAt)
    end
    r.resumedAt = nil
    r.sessionPaused = true
end

local function resumeActiveRunForSession(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    if r.sessionPaused then
        r.sessionPaused = false
        if not r.corpsePaused and not r.resumedAt and not r.loggedOutAt then
            r.resumedAt = now or ns.Now()
        end
    end
end

local isPlayerInCityOrResting

function Tracker.StartSession(auto)
    -- Pressing Start makes it the player's own session. A refused entrance may only take
    -- back what started, paused and resumed entirely by itself.
    if not auto then clearAutoStart() end
    local s = ensureSession()
    local now = ns.Now()
    local changed = false
    if pendingMap and pendingMap.pausedAt then
        local paused = math.max(0, now - pendingMap.pausedAt)
        pendingMap.pausedSec = (pendingMap.pausedSec or 0) + paused
        pendingMap.pausedAt = nil
    end
    if not s.running then
        perf.doorResume = auto and s.inDungeon and s.autoPauseReason and ns.db.hud.autoPauseIdle and now or nil
        if not s.startedAt then
            s.startedAt = now
            if ns.LootIdentity then ns.LootIdentity.Start(s) end
        end
        s.running = true
        s.autoPauseReason, s.parked = nil, nil
        -- Where the session farms decides where it may resume by itself. Start in the open world is the player's word
        -- for it, a click in town says nothing about the next farm.
        local inside = isInFarmInstance()
        if inside then s.inDungeon = true
        elseif inside == false and not auto and not isPlayerInCityOrResting(false) then s.inDungeon = nil end
        s.resumedAt = now
        switchActiveZone(s, now)
        Tracker.SnapshotConsumables()
        changed = true
    end
    if ns.db and type(ns.db.run) == "table" and ns.db.run.sessionPaused then
        resumeActiveRunForSession(now)
        changed = true
    end
    if ns.db.run and not ns.db.run.hadActivity and not ns.db.run.continuation then ns.db.run.measured = true end
    if changed then
        emitTrackerUpdated()
    end
end

-- Paused between two farms: resting, back outside or waiting for the first drop. The clock stands still, but what
-- demonstrably came from this session (a roll, a clam, disenchanting) may still finish. AFK and a pause by hand end that.
local BETWEEN_FARMS = { resting = true, outside = true, loot = true }

function Tracker.IsBetweenFarms(s)
    return s ~= nil and not s.running and BETWEEN_FARMS[s.autoPauseReason] == true
end
local isBetweenFarms = Tracker.IsBetweenFarms

function Tracker.PauseSession(autoReason)
    local s = ensureSession()
    local now = ns.Now()
    local wasRunning = s.running and true or false
    local timer = pendingMap or ns.db.run
    if timer and not timer.corpsePaused and not timer.loggedOutAt and (wasRunning or not autoReason) then
        if pendingMap then timer.pausedAt = timer.pausedAt or now end
        -- Pausing during a pull need not produce another combat start.
        local engaged = InCombatLockdown and InCombatLockdown()
        if ns.Plain(engaged) and engaged == true then
            timer.missedActivity, timer.measured, timer.hadActivity = true, false, true
        end
    end
    if wasRunning or not autoReason then ns.LootIdentity.Pause(BETWEEN_FARMS[autoReason] == true) end
    if autoReason == nil then
        s.autoPauseReason, s.parked = nil, nil
        clearAutoStart()
    elseif (autoReason == "afk" or BETWEEN_FARMS[autoReason]) and (s.running or s.autoPauseReason ~= nil) then
        s.autoPauseReason = autoReason
        if autoReason ~= "afk" then s.parked = true end
    end
    if wasRunning then
        flushActiveZoneTime(s, now)
        if ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
            s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
        end
        s.resumedAt = nil
        s.running = false
    end
    if wasRunning or autoReason == nil then
        pauseActiveRunForSession(now)
        emitTrackerUpdated()
    end
end

local function isPlayerAFK()
    local fn = UnitIsAFK
    if type(fn) ~= "function" then return false end
    local v = fn("player")
    if not ns.Plain(v) then return false end
    if type(v) == "boolean" then return v end
    if type(v) == "number" then return v ~= 0 end
    return false
end

local function isPlayerResting()
    local fn = IsResting
    if type(fn) ~= "function" then return false end
    local v = fn()
    if not ns.Plain(v) then return false end
    if type(v) == "boolean" then return v end
    if type(v) == "number" then return v ~= 0 end
    return false
end

local CAPITAL_CITIES = {
    ["orgrimmar"] = true,
    ["stormwind city"] = true,
    ["sturmwind"] = true,
    ["ironforge"] = true,
    ["eisenschmiede"] = true,
    ["darnassus"] = true,
    ["undercity"] = true,
    ["unterstadt"] = true,
    ["thunder bluff"] = true,
    ["donnerfels"] = true,
}

local lastCityRaw, lastCityResult
local function isCapitalCityZone(inFarm)
    if inFarm == nil then inFarm = isInFarmInstance() end
    if inFarm ~= false then return false end
    local z
    local fnReal = GetRealZoneText
    if type(fnReal) == "function" then
        local v = fnReal()
        if ns.PlainStr(v) and v ~= "" then z = v end
    end
    if not z then
        local fnZone = GetZoneText
        if type(fnZone) == "function" then
            local v = fnZone()
            if ns.PlainStr(v) and v ~= "" then z = v end
        end
    end
    if not z then return false end
    if z == lastCityRaw then return lastCityResult end
    local trimmed = z:match("^%s*(.-)%s*$")
    local res = false
    if trimmed and trimmed ~= "" then
        local norm = trimmed:gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü"):lower()
        res = CAPITAL_CITIES[norm] == true
    end
    lastCityRaw, lastCityResult = z, res
    return res
end

function isPlayerInCityOrResting(inFarm)
    return isPlayerResting() or isCapitalCityZone(inFarm)
end

local function isPlayerDeadOrGhost()
    if type(UnitIsDeadOrGhost) ~= "function" then return false end
    local ok, v = pcall(UnitIsDeadOrGhost, "player")
    return ok and v == true
end

local function finishStaleRunOutside(now, fromLoadingScreen)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    if Tracker.waitingForMap or isInFarmInstance() ~= false then return end
    -- Keep corpse-paused run while ghost-walking back to the portal, but end it once the player
    -- ports/zones into a city (resting) or finishes a loading screen alive outside the instance.
    if isPlayerInCityOrResting() or (fromLoadingScreen and not isPlayerDeadOrGhost()) then
        -- This callback precedes the lockout handler. Publish the exit before
        -- RUN_FINISHED so the recap can see the unreset dungeon immediately.
        if ns.Lockouts.GetCurrentInstance() then ns.Lockouts.ReconcileZone() end
        if ns.db.run then Tracker.FinishRun(now or ns.Now()) end
    end
end

function Tracker.CheckIdleAutoPause(inFarm, now)
    if Tracker.waitingForMap then return false end
    local s = ensureSession()
    local resting = isPlayerInCityOrResting(inFarm)
    if resting and ns.db and ns.db.run then
        finishStaleRunOutside(now or ns.Now(), false)
    end
    if not (ns.db and ns.db.hud and ns.db.hud.autoPauseIdle) then
        if s.autoPauseReason ~= nil then
            if s.inDungeon or s.autoPauseReason == "loot" then
                -- Switched off between two runs: from now on that time counts, and the next dungeon isn't missed.
                Tracker.StartSession(true)
                return true
            end
            s.autoPauseReason, s.parked = nil, nil
            emitTrackerUpdated()
            return true
        end
        return false
    end
    if inFarm == nil then inFarm = isInFarmInstance() end
    if inFarm and ns.db.run and ns.db.run.refused and not s.running then return false end
    if inFarm and s.running then s.inDungeon = true end
    local afk = isPlayerAFK()
    local idleReason = afk and "afk" or (resting and "resting" or nil)
    if not idleReason and not inFarm then
        if s.running then
            -- Out of the dungeon. A corpse run belongs to the farm, and the exit itself is confirmed first.
            if s.inDungeon and inFarm == false and not ns.Lockouts.GetCurrentInstance() and not isPlayerDeadOrGhost() then
                idleReason = "outside"
            end
        elseif s.autoPauseReason ~= nil and (s.inDungeon or s.parked or s.autoPauseReason == "resting")
            and not (ns.db.run and ns.db.run.corpsePaused and isPlayerDeadOrGhost()) then
            -- Leaving town is not farming yet. A dungeon session goes on in the next dungeon, any other with its first drop.
            -- Sessions from before 1.5.2 rest without the parked mark.
            idleReason = s.inDungeon and "outside" or "loot"
        end
    end
    if idleReason then
        if s.running then
            Tracker.PauseSession(idleReason)
            return true
        elseif s.autoPauseReason ~= nil and s.autoPauseReason ~= idleReason then
            if idleReason == "afk" then ns.LootIdentity.Pause(false) end
            s.autoPauseReason = idleReason
            if idleReason ~= "afk" then s.parked = true end
            emitTrackerUpdated()
            return true
        end
    else
        if not s.running and s.autoPauseReason ~= nil then
            Tracker.StartSession(true)
            return true
        end
    end
    return false
end

function Tracker.TogglePause()
    local s = ensureSession()
    if s.running then
        Tracker.PauseSession()
    else
        Tracker.StartSession()
    end
end

-- A manual pause or AFK must never leave a new untracked secure action
-- armed. Processing verified session drops while resting is intentional.
function Tracker.CanProcessLoot()
    local s = ns.db and ns.db.session
    return s and (s.running or isBetweenFarms(s))
end

-- Selling an existing drop can complete its receipt even on manual pause.
function Tracker.HasSessionContext()
    local s = ns.db and ns.db.session
    if type(s) ~= "table" then return false end
    if s.running == true or s.startedAt ~= nil then return true end
    return type(s.items) == "table" and next(s.items) ~= nil
end

-- The HUD reads this every second. Rebuild only after loot or a price change.
local function runTotals(run, s, freeze)
    if not run.liveItems or freeze then
        local sum, vendor, pending = 0, 0, 0
        if run.items and s and s.items then
            for key, count in pairs(run.items) do
                local entry = s.items[key]
                if entry and count > 0 then
                    if entry.pendingQualityCheck then
                        pending = pending + count
                        if freeze then deferPrice(run, entry, count) end
                    else
                        local sale = run.sold and run.sold[key]
                        local fixed, est = splitValue(entry, count, sale and sale.count, sale and sale.copper)
                        sum, vendor = sum + fixed + est, vendor + fixed
                    end
                end
            end
        end
        run.liveItems, run.liveVendor, run.livePending = sum, vendor, pending
    end
    local items = (run.frozenItemCopper or 0) + run.liveItems
    local vendor = (run.frozenVendorCopper or 0) + run.liveVendor
    local pending = (run.pendingCount or 0) + run.livePending
    if freeze then
        run.frozenItemCopper, run.frozenVendorCopper, run.pendingCount = items, vendor, pending
        run.items, run.liveItems, run.lootSerial, run.sold = {}, nil, nil, nil
    end
    local raw = run.rawCopper or 0
    return raw + items, raw + vendor, pending
end

-- LOOT_OPENED distinguishes a bag from a world drop but does not identify
-- a manually opened container. Keep its contents in the active session
-- without awarding them to whichever dungeon happens to be open now.
local function lootDestination(s, followup, isPushed)
    local zone
    if followup then
        if pendingMap and followup.run and followup.run == pendingMap.lootSerial then return nil, pendingMap end
        zone = followup.zone
    elseif ns.Lockouts.IsItemLoot() then
        return
    elseif pendingMap then
        if not isPushed then return nil, pendingMap end
        return
    else
        local name, instance
        zone, name, instance = currentFarmZone()
        recordZoneMeta(s, zone, name, instance)
    end
    local run = ns.db and ns.db.run
    if isPushed or type(run) ~= "table" then return zone end
    if run.corpsePaused and not (followup and (followup.roll or followup.combine)) then return zone end
    if followup and followup.disenchant and run.continuation
        and ns.RunReview.Owns(ns.RunReview.Previous(run), followup.run) then return zone, run end
    -- The same map can already be on the next run.
    if followup and (not followup.run or followup.run ~= run.lootSerial
        or zone ~= "inst:" .. run.key) then return zone end
    return zone, run
end

local function freezeSessionRun(run, session)
    if run.hadActivity then run.previousSession = run.previousSession or session.startedAt end
    runTotals(run, session, true)
end

function Tracker.ResetSession(startImmediately)
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    clearAutoStart()
    if type(ns.db.session) == "table" then
        ns.RunReview.LogSession(ns.db.session, Tracker.FillStats(perf.statsScratch, now), now)
        flushActiveZoneTime(ns.db.session, now)
        commitSessionToLifetime(ns.db.session, now)
        if type(ns.db.run) == "table" then freezeSessionRun(ns.db.run, ns.db.session) end
        for _, parked in pairs(ns.db.parkedRuns or {}) do freezeSessionRun(parked, ns.db.session) end
        if ns.BagActions and ns.BagActions.PersistSessionVendorLoot then
            ns.BagActions.PersistSessionVendorLoot()
        end
    end
    openLoot, rolls, pendingMap = nil, {}, nil
    pendingCombine, recentCombine = nil, nil
    combineRows = {}
    perf.itemKeys, perf.itemKeyN = {}, 0
    perf.gearVariants, perf.gearVariantN = {}, 0
    perf.sortedDirty = true
    pendingRepairAmount, repairAllQuote, lastMerchantSpend, repairGraceUntil = 0, 0, nil, nil
    receiptRepairs, earlyRepair = 0, nil
    ns.db.sessionSerial = (ns.db.sessionSerial or 0) + 1
    ns.db.session = newSession(startImmediately and true or false, now)
    validatedSession = ns.db.session
    ns.LootIdentity.Start(ns.db.session)
    if startImmediately then
        if ns.db.run and not ns.db.run.hadActivity and not ns.db.run.continuation then ns.db.run.measured = true end
        switchActiveZone(ns.db.session, now)
    end
    resumeActiveRunForSession(now)
    Tracker.SnapshotConsumables()
    ns.Emit("SESSION_ITEMS_CHANGED")
    emitTrackerUpdated()
end

-- The New button. In the middle of a dungeon the farm goes on, so the fresh session takes over the running clock.
-- One paused by hand waits for Start, unless sessions start by themselves in instances.
function Tracker.NewSession()
    local s = ensureSession()
    local inside = isInFarmInstance()
    if inside == nil then inside = ns.Lockouts.GetCurrentInstance() ~= nil end
    if not inside then
        -- A corpse run belongs to the dungeon.
        inside = ns.db.run ~= nil and ns.db.run.corpsePaused == true and isPlayerDeadOrGhost()
    end
    local goesOn = inside and (s.running or s.autoPauseReason ~= nil or ns.db.hud.autoStart == true)
    Tracker.ResetSession(goesOn)
    if goesOn then ns.db.session.inDungeon = true end
end

local function sortZonesTotal(a, b)
    if a.total ~= b.total then return a.total > b.total end
    if (a.runs or 0) ~= (b.runs or 0) then return (a.runs or 0) > (b.runs or 0) end
    return a.key < b.key
end

local function sortZonesGph(a, b)
    local av, bv = a.gph or 0, b.gph or 0
    if av ~= bv then return av > bv end
    return sortZonesTotal(a, b)
end

local function sortZonesSafeGph(a, b)
    local av, bv = a.safeGph or 0, b.safeGph or 0
    if av ~= bv then return av > bv end
    return sortZonesTotal(a, b)
end

local ZONE_SORTS = { total = sortZonesTotal, gph = sortZonesGph, safeGph = sortZonesSafeGph }

-- A rate can rise on the very first second and then fall as time passes.
-- Use the same tie breakers as a full refresh in either direction.
function Tracker.ZoneMoved(zones, i, mode)
    local before = ZONE_SORTS[mode]
    return (i > 1 and before(zones[i], zones[i - 1]))
        or (i < #zones and before(zones[i + 1], zones[i]))
end

local function sortItemsByValue(a, b)
    if (a.totalValue or 0) ~= (b.totalValue or 0) then
        return (a.totalValue or 0) > (b.totalValue or 0)
    end
    if (a.lastAt or 0) ~= (b.lastAt or 0) then return (a.lastAt or 0) > (b.lastAt or 0) end
    return tostring(a.key) < tostring(b.key)
end

-- One corpse can fill several rows in the same second, so the running number decides.
local function sortItemsByLatest(a, b)
    if (a.lastAt or 0) ~= (b.lastAt or 0) then return (a.lastAt or 0) > (b.lastAt or 0) end
    if (a.lastSerial or 0) ~= (b.lastSerial or 0) then return (a.lastSerial or 0) > (b.lastSerial or 0) end
    return sortItemsByValue(a, b)
end

local function sortBestRuns(a, b)
    if a.bestSec ~= b.bestSec then return a.bestSec < b.bestSec end
    return (a.name or "") < (b.name or "")
end

function Tracker.GetLifetimeStats(now, instancesOnly, sortBy)
    local t = now or ns.Now()
    local lt = ensureLifetime()
    local snap = {
        elapsed = lt.elapsed or 0,
        rawCopper = lt.rawCopper or 0,
        vendorCopper = lt.vendorCopper or 0,
        ahEstCopper = lt.ahEstCopper or 0,
        pendingCount = lt.pendingCount or 0,
        repairCopper = lt.repairCopper or 0,
        consumableCopper = lt.consumableCopper or 0,
        zones = {},
    }
    for zk, z in pairs(lt.zones) do
        if type(z) == "table" then
            snap.zones[zk] = {
                key = zk,
                name = z.name or zk,
                isInstance = z.isInstance and true or false,
                rawCopper = z.rawCopper or 0,
                vendorCopper = z.vendorCopper or 0,
                ahEstCopper = z.ahEstCopper or 0,
                runs = z.runs or 0,
                elapsed = z.elapsed or 0,
                runSec = z.runSec or 0,
                measuredRuns = z.measuredRuns or 0,
                measuredCopper = z.measuredCopper or 0,
                measuredSec = z.measuredSec or 0,
            }
        end
    end
    accumulateSessionInto(snap, ns.db and ns.db.session, t)

    local pcfg = ns.db and ns.db.prices or {}
    local repairs = pcfg.deductRepairs and snap.repairCopper or 0
    local consumables = pcfg.deductConsumables and snap.consumableCopper or 0
    local costs = repairs + consumables
    local confirmed = snap.rawCopper + snap.vendorCopper
    local gross = snap.rawCopper + snap.vendorCopper + snap.ahEstCopper
    local total = gross - costs
    local avgGph = (snap.elapsed >= 60)
        and math.floor(total * 3600 / snap.elapsed + 0.5) or 0

    local zoneList = {}
    for _, z in pairs(snap.zones) do
        local zElapsed = z.elapsed or 0
        local zConfirmed = z.rawCopper + z.vendorCopper
        local zTotal = zConfirmed + z.ahEstCopper
        if (not instancesOnly or z.isInstance) and (zTotal > 0 or (z.runs or 0) > 0) then
            z.elapsed = zElapsed
            z.confirmed = zConfirmed
            z.total = zTotal
            z.gph = (zTotal > 0 and zElapsed >= 60)
                and math.floor(zTotal * 3600 / zElapsed + 0.5) or 0
            z.safeGph = (zConfirmed > 0 and zElapsed >= 60)
                and math.floor(zConfirmed * 3600 / zElapsed + 0.5) or 0
            -- Compare complete observations only, never live loot against finished-run counts.
            if z.isInstance and (z.measuredRuns or 0) > 0 then
                z.avgPerRun = math.floor(z.measuredCopper / z.measuredRuns + 0.5)
                z.avgRunSec = math.floor(z.measuredSec / z.measuredRuns + 0.5)
                local seconds = math.max(z.measuredSec, z.measuredRuns * 3600 / ns.FOREVER_CAP)
                z.capGph = math.floor(z.measuredCopper * 3600 / seconds + 0.5)
            end
            zoneList[#zoneList + 1] = z
        end
    end
    local mode = (sortBy == "gph" or sortBy == "safeGph") and sortBy or "total"
    table.sort(zoneList, ZONE_SORTS[mode])

    return {
        elapsed = snap.elapsed,
        rawCopper = snap.rawCopper,
        vendorCopper = snap.vendorCopper,
        ahEstCopper = snap.ahEstCopper,
        repairCopper = snap.repairCopper,
        consumableCopper = snap.consumableCopper,
        costs = costs,
        confirmed = confirmed,
        gross = gross,
        pendingCount = snap.pendingCount or 0,
        total = total,
        avgGph = avgGph,
        hasAH = snap.ahEstCopper > 0,
        zones = zoneList,
    }
end

local function ensureStatsTrim(s)
    if type(s.statsTrim) ~= "table" then
        s.statsTrim = {
            elapsed = 0,
            rawCopper = 0,
            repairCopper = 0,
            consumableCopper = 0,
            zoneElapsed = {},
            zoneRaw = {},
            zoneItems = {},
        }
    end
    local trim = s.statsTrim
    if type(trim.zoneElapsed) ~= "table" then trim.zoneElapsed = {} end
    if type(trim.zoneRaw) ~= "table" then trim.zoneRaw = {} end
    if type(trim.zoneItems) ~= "table" then trim.zoneItems = {} end
    return trim
end

local function flushRunningSessionForTrim(s, now)
    if type(s) ~= "table" or not s.running then return end
    if ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
        s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
        s.resumedAt = now
    end
    local curKey = s.activeZoneKey
    flushActiveZoneTime(s, now)
    if curKey then
        s.activeZoneKey = curKey
        s.activeZoneSince = now
    end
end

local function detachRunStats(zoneKey)
    local function detach(r)
        if type(r) == "table" and (not zoneKey or (r.key and "inst:" .. r.key == zoneKey)) then r.excludedFromStats = true end
    end
    detach(ns.db.run)
    for _, r in pairs(ns.db.parkedRuns or {}) do detach(r) end
    for _, slot in ipairs(ns.db.lockouts) do detach(slot.partial) end
    for _, r in ipairs(ns.db.runHistory) do
        detach(r)
    end
end

function Tracker.ResetLifetime()
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    detachRunStats()
    ns.db.lifetime = {
        elapsed = 0,
        rawCopper = 0,
        vendorCopper = 0,
        ahEstCopper = 0,
        repairCopper = 0,
        consumableCopper = 0,
        zones = {},
    }
    -- Also trim the current active/paused session's accumulated contribution from stats
    -- without disrupting the live HUD/session itself (and prevent re-commit on session reset).
    local s = ns.db.session
    if type(s) == "table" then
        flushRunningSessionForTrim(s, now)
        local trim = {
            elapsed = s.elapsed or 0,
            rawCopper = s.rawCopper or 0,
            repairCopper = s.repairCopper or 0,
            consumableCopper = s.consumableCopper or 0,
            zoneElapsed = {},
            zoneRaw = {},
            zoneItems = {},
        }
        if type(s.zoneElapsed) == "table" then
            for zk, sec in pairs(s.zoneElapsed) do
                if ns.PlainNum(sec) and sec > 0 then trim.zoneElapsed[zk] = sec end
            end
        end
        if type(s.zoneRaw) == "table" then
            for zk, amt in pairs(s.zoneRaw) do
                if ns.PlainNum(amt) and amt > 0 then trim.zoneRaw[zk] = amt end
            end
        end
        if type(s.items) == "table" then
            for itemKey, entry in pairs(s.items) do
                local map = {}
                entry.soldByZone = nil
                if type(entry.zoneCounts) == "table" then
                    local sumZones = 0
                    for zk, cnt in pairs(entry.zoneCounts) do
                        if ns.PlainNum(cnt) and cnt > 0 then
                            map[zk] = cnt
                            sumZones = sumZones + cnt
                        end
                    end
                    local unz = math.max(0, (entry.count or 0) - sumZones)
                    if unz > 0 then map["__none__"] = unz end
                else
                    local zk = entry.zoneKey or "__none__"
                    if (entry.count or 0) > 0 then map[zk] = entry.count end
                end
                if next(map) then trim.zoneItems[itemKey] = map end
            end
        end
        s.statsTrim = trim
        ns.LootIdentity.Trim(s)
    end
    emitTrackerUpdated()
end

function Tracker.RemoveLifetimeZone(zoneKey)
    if not ns.PlainStr(zoneKey) or zoneKey == "" then return false end
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    local lt = ensureLifetime()
    local removed = false
    if lt.pendingItems then
        for i = #lt.pendingItems, 1, -1 do
            local p = lt.pendingItems[i]
            if p.zoneKey == zoneKey then
                lt.pendingCount = lt.pendingCount - p.count
                table.remove(lt.pendingItems, i)
            end
        end
        if #lt.pendingItems == 0 then lt.pendingItems = nil end
    end

    -- Use the same time base on either side of New. Round the retained
    -- cost once across both ledgers, even if a spot has no price yet.
    local s = ns.db.session
    flushRunningSessionForTrim(s, now)
    local trim = s and ensureStatsTrim(s)
    local before = (lt.elapsed or 0) + (s and max(0, s.elapsed - (trim.elapsed or 0)) or 0)
    local z = lt.zones and lt.zones[zoneKey]
    if type(z) == "table" then
        lt.elapsed = max(0, (lt.elapsed or 0) - (z.elapsed or 0))
        lt.rawCopper = math.max(0, (lt.rawCopper or 0) - (z.rawCopper or 0))
        lt.vendorCopper = math.max(0, (lt.vendorCopper or 0) - (z.vendorCopper or 0))
        lt.ahEstCopper = math.max(0, (lt.ahEstCopper or 0) - (z.ahEstCopper or 0))
        lt.zones[zoneKey] = nil
        removed = true
    end

    if s then
        local sessEl = (type(s.zoneElapsed) == "table" and s.zoneElapsed[zoneKey]) or 0
        local prevEl = trim.zoneElapsed[zoneKey] or 0
        if sessEl > prevEl then
            trim.zoneElapsed[zoneKey] = sessEl
            trim.elapsed = math.min(s.elapsed or 0, (trim.elapsed or 0) + (sessEl - prevEl))
            removed = true
        end
        local sessRaw = (type(s.zoneRaw) == "table" and s.zoneRaw[zoneKey]) or 0
        local prevRaw = trim.zoneRaw[zoneKey] or 0
        if sessRaw > prevRaw then
            trim.zoneRaw[zoneKey] = sessRaw
            trim.rawCopper = math.min(s.rawCopper or 0, (trim.rawCopper or 0) + (sessRaw - prevRaw))
            removed = true
        end
        if type(s.items) == "table" then
            for itemKey, entry in pairs(s.items) do
                local cnt = 0
                if entry.soldByZone then entry.soldByZone[zoneKey] = nil end
                if type(entry.zoneCounts) == "table" then
                    cnt = entry.zoneCounts[zoneKey] or 0
                elseif entry.zoneKey == zoneKey then
                    cnt = entry.count or 0
                end
                if cnt > 0 then
                    local map = trim.zoneItems[itemKey]
                    if type(map) ~= "table" then
                        map = {}
                        trim.zoneItems[itemKey] = map
                    end
                    if cnt > (map[zoneKey] or 0) then
                        map[zoneKey] = cnt
                        removed = true
                    end
                end
            end
        end
    end

    if removed then
        local after = (lt.elapsed or 0) + (s and max(0, s.elapsed - (trim.elapsed or 0)) or 0)
        if after < before then
            local ratio = after / before
            for _, field in ipairs({ "repairCopper", "consumableCopper" }) do
                local archived = lt[field] or 0
                local active = s and max(0, s[field] - (trim[field] or 0)) or 0
                lt[field] = floor(archived * ratio + 0.5)
                if s then trim[field] = s[field] - (floor((archived + active) * ratio + 0.5) - lt[field]) end
            end
        end
        detachRunStats(zoneKey)
        if s then ns.LootIdentity.Trim(s, zoneKey) end
        emitTrackerUpdated()
    end
    return removed
end

-- ---------------------------------------------------------------------------
-- Loot & gold recording, including outstanding rolls and verified containers
-- ---------------------------------------------------------------------------
local function addSale(t, key, count, copper)
    local sale = t[key]
    if not sale then sale = { count = 0, copper = 0 }; t[key] = sale end
    sale.count, sale.copper = sale.count + count, sale.copper + copper
end

local function updateRecentPrice(row, entry)
    local qty = row.qty or 1
    local fixed, est = splitValue(entry, qty, row.soldCount, row.soldCopper)
    row.totalValue = fixed + est
    row.unitValue = math.floor(row.totalValue / qty + 0.5)
    row.source = row.soldCount == qty and "VND" or entry.source
end

local function recordSalePart(s, item, origin, qty)
    local entry = item.entry
    local paid = item.unitPrice * qty
    if entry.missingVisit then ns.RunReview.CloseMissing(origin.run, item.key, qty) end
    if not origin.trimmed then
        entry.soldByZone = entry.soldByZone or {}
        local zone = origin.zone or (not entry.zoneCounts and entry.zoneKey)
        addSale(entry.soldByZone, zone or "__none__", qty, paid)
    end
    local run = ns.db.run
    if run and origin.run and origin.run == run.lootSerial and run.items[item.key] then
        run.sold = run.sold or {}
        addSale(run.sold, item.key, qty, paid)
    end
    for i = #s.recent, 1, -1 do
        local row = s.recent[i]
        if row.key == item.key and row.zone == origin.zone and row.run == origin.run then
            local take = math.min(qty, (row.qty or 1) - (row.soldCount or 0))
            row.soldCount = (row.soldCount or 0) + take
            row.soldCopper = (row.soldCopper or 0) + take * item.unitPrice
            updateRecentPrice(row, entry)
            qty = qty - take
            if qty == 0 then break end
        end
    end
end

-- Both sale paths require a matching payment and a departed stack.
-- Older grey items, previous sessions and unproven copies don't earn
-- session gold. Finished runs retain their value at the exit.
function Tracker.ConfirmSale(item)
    -- The HIVE click and the buyback observer can see the same payment.
    -- They have different offer tables but share the original loot record.
    local receipt = item.origin or item
    if receipt.saleRecorded then return false end
    -- The merchant may close before the stack leaves the bag. Only
    -- subtract it from a baseline that still included this exact sale.
    local prev = consumableSnap and consumableSnap[item.id]
    if prev then
        if prev.sales and prev.sales[item.guid] == item.stackCount then
            prev.count = prev.count - item.stackCount
            prev.sales[item.guid] = nil
        elseif prev.unknown then
            -- Indistinguishable from an earlier departure. Rebase this type only.
            consumableSnap[item.id] = nil
        end
    end
    local s, origin = ns.db.session, item.origin
    local entry = s and s.items[item.key]
    if not entry or entry ~= item.entry or item.fromPending then return false end
    receipt.saleRecorded = true
    if item.manualReview == "bound" then
        entry.reviewedSales = (entry.reviewedSales or 0) + item.stackCount
        return false
    end
    if not origin then return false end
    local excluded = math.min(item.stackCount, origin.filtered or 0)
    local filtered = math.min(excluded, entry.filteredCount or 0)
    local qty = math.max(0, math.min(item.stackCount - excluded, entry.count - (entry.soldCount or 0)))
    if filtered > 0 then entry.filteredCount = entry.filteredCount - filtered end
    -- One receipt per proven stack, including units hidden by the quality
    -- filter. Neither the batch total (old junk) nor PLAYER_MONEY is income.
    s.salesCopper = s.salesCopper + item.unitPrice * (qty + filtered)
    if qty == 0 then return filtered > 0 end
    local canInc = not entry.pendingQualityCheck
        and type(s.vendorCopper) == "number" and type(s.ahEstCopper) == "number"
        and type(s.valuedSalesCopper) == "number"
        and type(s.demonicRuneCount) == "number" and type(s.demonicRuneCopper) == "number"
    local oldFixed, oldEst, oldRecv, oldRC, oldRV = 0, 0, 0, 0, 0
    if canInc then
        oldFixed, oldEst, oldRecv = splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
        oldRC, oldRV = demonicRunePart(entry, oldEst)
    end
    entry.soldCount = (entry.soldCount or 0) + qty
    entry.soldCopper = (entry.soldCopper or 0) + item.unitPrice * qty
    if canInc then
        local newFixed, newEst, newRecv = splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
        local newRC, newRV = demonicRunePart(entry, newEst)
        entry.totalValue = newFixed + newEst
        s.vendorCopper = s.vendorCopper + (newFixed - oldFixed)
        s.ahEstCopper = s.ahEstCopper + (newEst - oldEst)
        s.valuedSalesCopper = s.valuedSalesCopper + (newRecv - oldRecv)
        s.itemCopper = s.vendorCopper + s.ahEstCopper
        s.demonicRuneCount = s.demonicRuneCount + (newRC - oldRC)
        s.demonicRuneCopper = s.demonicRuneCopper + (newRV - oldRV)
        if ns.db.run then ns.db.run.liveItems = nil end
        if ns.db.parkedRuns then
            for _, run in pairs(ns.db.parkedRuns) do run.liveItems = nil end
        end
        perf.sortedDirty = true
    else
        perf.salesNeedRecompute = true
    end
    if origin.parts then
        for _, part in ipairs(origin.parts) do
            local take = min(qty, part.count)
            recordSalePart(s, item, part, take)
            qty = qty - take
            if qty == 0 then break end
        end
    else
        recordSalePart(s, item, origin, qty)
    end
    return true
end

function Tracker.RefreshSales()
    local s = ns.db.session
    if perf.salesNeedRecompute or type(s.vendorCopper) ~= "number" or type(s.valuedSalesCopper) ~= "number" then
        perf.salesNeedRecompute = nil
        recomputeItemTotal(s)
        perf.sortedDirty = true
    end
    emitTrackerUpdated()
end

function Tracker.ForceVendorItem(key)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    local meta = ns.Prices.GetItemMeta(entry.link, entry.id)
    rememberPriceData(s, entry, meta)
    if not entry.forcedVendor then entry.autoVendor = entry.source == "VND" and not entry.stale end
    entry.forcedVendor = true
    if entry.vendorPrice ~= nil then
        entry.unitValue = entry.vendorPrice
        entry.totalValue = entry.unitValue * (entry.count or 1)
        entry.source, entry.stale = "VND", false
    end
    for i = 1, #s.recent do
        if s.recent[i].key == key then
            updateRecentPrice(s.recent[i], entry)
        end
    end
    recomputeItemTotal(s)
    perf.sortedDirty = true
    ns.Emit("SESSION_ITEMS_CHANGED")
    emitTrackerUpdated()
end

function Tracker.ToggleForceVendorItem(key)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    if entry.forcedVendor then
        entry.forcedVendor, entry.autoVendor = nil, nil
        entry.source = nil
        Tracker.RevalueAllItems()
        ns.Emit("SESSION_ITEMS_CHANGED")
    else
        Tracker.ForceVendorItem(key)
    end
end

function Tracker.ToggleVendorOverride(key, itemID)
    local s = ensureSession()
    local entry = key and s.items[key]
    if entry and entry.ambiguousVariant then return false end
    local id = itemID or (entry and entry.id)
    if not ns.PlainNum(id) and entry and ns.PlainStr(entry.link) then
        id = tonumber(entry.link:match("item:(%d+)"))
    end
    if not ns.PlainNum(id) then return false end
    local meta = entry and { name = entry.name, link = entry.link, quality = entry.quality, icon = entry.icon } or nil
    local prevForced, prevAuto = entry and entry.forcedVendor, entry and entry.autoVendor
    if entry then entry.forcedVendor, entry.autoVendor = nil, nil end
    local on, err = ns.Prices.ToggleVendorOverride(id, key, meta)
    if err and entry then
        entry.forcedVendor, entry.autoVendor = prevForced, prevAuto
    end
    return on, err
end

function Tracker.SetItemRule(key, itemID, mode, copper, sell, itemLink)
    local s = ensureSession()
    local entry = key and s.items[key]
    if entry and entry.ambiguousVariant then return false, "ambiguous" end
    local id = itemID or (entry and entry.id)
    if not ns.PlainNum(id) and (itemLink or (entry and entry.link)) then
        id = tonumber(tostring(itemLink or entry.link):match("item:(%d+)"))
    end
    if not ns.PlainNum(id) or id <= 0 then return false, "invalid" end
    local meta = entry and {
        name = entry.name,
        link = entry.link or itemLink,
        quality = entry.quality,
        icon = entry.icon,
    } or (itemLink and { link = itemLink } or nil)
    local prevForced, prevAuto = entry and entry.forcedVendor, entry and entry.autoVendor
    if entry then entry.forcedVendor, entry.autoVendor = nil, nil end
    local ok, err = ns.Prices.SetItemRule(id, key, mode, copper, sell, meta)
    if not ok then
        if entry then entry.forcedVendor, entry.autoVendor = prevForced, prevAuto end
        return false, err or "invalid"
    end
    return true
end

function Tracker.RemoveItem(key, filtered)
    local s = ensureSession()
    if not key or not s.items[key] then return end
    if s.items[key].missingVisit then ns.RunReview.CloseMissing(nil, key) end
    if filtered then
        local entry = s.items[key]
        ns.LootIdentity.Filter(s, key)
        entry.filteredCount = (entry.filteredCount or 0) + entry.count
        entry.count, entry.totalValue, entry.zoneCounts = 0, 0, {}
        entry.pendingQualityCheck, entry.pendingDropAlertQty, entry.pendingRevalue = nil, nil, nil
    else
        ns.LootIdentity.Revoke(s, key)
        countCombineRow(s.items[key].id, -1)
        s.items[key] = nil
    end
    if s.statsTrim and s.statsTrim.zoneItems then s.statsTrim.zoneItems[key] = nil end
    if pendingMap then pendingMap.items[key] = nil end
    for _, parked in pairs(ns.db.parkedRuns or {}) do
        if parked.items then parked.items[key] = nil end
        if parked.sold then parked.sold[key] = nil end
    end
    if ns.db and type(ns.db.run) == "table" and type(ns.db.run.items) == "table" then
        ns.db.run.items[key] = nil
        if ns.db.run.sold then ns.db.run.sold[key] = nil end
    end
    local kept = {}
    for i = 1, #s.recent do
        if s.recent[i].key ~= key then kept[#kept + 1] = s.recent[i] end
    end
    s.recent = kept
    recomputeItemTotal(s)
    perf.sortedDirty = true
    ns.Emit("SESSION_ITEMS_CHANGED")
    emitTrackerUpdated()
end

local function removeLootPart(s, key, entry, drop, origin)
    -- Only remove unsold units from the matching run. Identical drops
    -- elsewhere and confirmed vendor proceeds remain in the recent list.
    local remaining = drop
    for i = #s.recent, 1, -1 do
        local row = s.recent[i]
        if row.key == key and (not origin or (row.run == origin.run and row.zone == origin.zone)) then
            local qtyLeft = row.qty or 1
            local take = math.min(remaining, qtyLeft - (row.soldCount or 0))
            if take == qtyLeft then
                table.remove(s.recent, i)
            elseif take > 0 then
                row.qty = qtyLeft - take
                updateRecentPrice(row, entry)
            end
            remaining = remaining - take
            if remaining == 0 then break end
        end
    end
    entry.count = entry.count - drop
    local run = ns.db and ns.db.run
    if pendingMap and origin and origin.run and origin.run == pendingMap.lootSerial then run = pendingMap end
    if run and run.items and run.items[key] and (not origin or (origin.run and origin.run == run.lootSerial)) then
        local nextRunCnt = run.items[key] - drop
        run.items[key] = (nextRunCnt > 0) and nextRunCnt or nil
    end
    if type(entry.zoneCounts) == "table" then
        local rem = drop
        local curZ
        if origin then curZ = origin.zone else curZ = currentFarmZone() end
        if curZ and entry.zoneCounts[curZ] and entry.zoneCounts[curZ] > 0 then
            local take = math.min(rem, entry.zoneCounts[curZ])
            entry.zoneCounts[curZ] = entry.zoneCounts[curZ] - take
            if entry.zoneCounts[curZ] <= 0 then entry.zoneCounts[curZ] = nil end
            rem = rem - take
        end
        if rem > 0 and not origin then
            for zk, cnt in pairs(entry.zoneCounts) do
                if rem <= 0 then break end
                local take = math.min(rem, cnt)
                entry.zoneCounts[zk] = cnt - take
                if entry.zoneCounts[zk] <= 0 then entry.zoneCounts[zk] = nil end
                rem = rem - take
            end
        end
    end
    local trim = s.statsTrim and s.statsTrim.zoneItems and s.statsTrim.zoneItems[key]
    if trim then
        for zone, old in pairs(trim) do
            if origin and origin.trimmed and zone == (origin.zone or "__none__") then old = math.max(0, old - drop) end
            local zoneRemaining = entry.zoneCounts and entry.zoneCounts[zone] or 0
            if zone == "__none__" then
                zoneRemaining = entry.count
                for _, n in pairs(entry.zoneCounts or {}) do zoneRemaining = zoneRemaining - n end
            end
            trim[zone] = old > 0 and zoneRemaining > 0 and math.min(old, zoneRemaining) or nil
        end
    end
end

function Tracker.DecrementItem(key, qty, origin)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    local drop = math.min(math.max(1, tonumber(qty) or 1), ns.LootIdentity.LootedCount(entry))
    if drop <= 0 then return end
    if entry.missingVisit and origin then ns.RunReview.CloseMissing(origin.run, key, drop) end
    if entry.looter and not COMBINE_INPUT_ITEMS[entry.id] then
        ns.RunReview.ConsumeGear(ns.db.run, origin, key)
    end
    if (entry.count or 0) + (entry.filteredCount or 0) <= drop then
        Tracker.RemoveItem(key)
        return
    end
    local filtered = math.min(drop, origin and origin.filtered or 0, entry.filteredCount or 0)
    if filtered > 0 then
        entry.filteredCount = entry.filteredCount - filtered
        drop = drop - filtered
        if drop == 0 then return end
    end
    if origin and origin.parts then
        for _, part in ipairs(origin.parts) do
            local take = math.min(drop, part.count)
            removeLootPart(s, key, entry, take, part)
            drop = drop - take
            if drop == 0 then break end
        end
    else
        removeLootPart(s, key, entry, drop, origin)
    end
    recomputeItemTotal(s)
    perf.sortedDirty = true
    ns.Emit("SESSION_ITEMS_CHANGED")
    emitTrackerUpdated()
end

local function maybeEmitBigDrop(name, quality, icon, qty, dropValue, source)
    if not ns.db or not ns.db.hud or not ns.db.hud.dropAlert then return end
    local minCopper = (tonumber(ns.db.hud.dropAlertGold) or 20) * 10000
    if ns.PlainNum(dropValue) and dropValue >= minCopper then
        ns.Emit("BIG_DROP", {
            name = name or "Item",
            quality = quality or 1,
            icon = icon or 134400,
            qty = qty or 1,
            totalValue = dropValue,
            source = source or "VND",
        })
    end
end

local function addMeasuredRun(z, duration, copper, confirmed, at, visit)
    ns.RunReview.Record(z, at, copper, confirmed, visit)
    z.measuredRuns = (z.measuredRuns or 0) + 1
    z.measuredSec = (z.measuredSec or 0) + duration
    z.measuredCopper = (z.measuredCopper or 0) + copper
end

-- A finished run is a price snapshot. A roll initiated inside it is still
-- part of that snapshot even when the outcome arrives after the portal.
-- Never add another duration, run or sample for that late piece.
local function commitRunValue(run)
    if run.partial or not run.measured or run.excludedFromStats or run.pendingCount > 0 then return end
    local z = ns.db.lifetime.zones["inst:" .. run.key]
    if not z then return end
    if run.countedCopper then
        z.measuredCopper = z.measuredCopper + run.copper - run.countedCopper
        ns.RunReview.Amend(z, run)
        run.countedCopper = nil
    else
        addMeasuredRun(z, run.duration, run.copper, run.confirmed, run.at, run.visit)
    end
end

-- Only settle previously missing prices, once. A later market change
-- cannot rewrite the first leg of a visit, even after another return.
local function settleVisit(run, key)
    if not run or not run.continuation then return end
    local prev = ns.RunReview.Previous(run)
    if not prev or not prev.missing or prev.ledger ~= ns.db.sessionSerial
        or (key and not prev.missing[key]) then return end
    local changed
    for k, part in pairs(prev.missing) do
        local entry = ns.db.session.items[k]
        if (not key or k == key) and entry and not entry.missingPrice and not entry.pendingQualityCheck then
            local fixed, est = splitValue(entry, part.count)
            local delta, safe = fixed + est - part.total, fixed - part.fixed
            if not changed and prev.pendingCount == 0 then prev.countedCopper = prev.copper end
            prev.copper, prev.confirmed = prev.copper + delta, prev.confirmed + safe
            local gear = prev.combineValues and prev.combineValues[k]
            if gear then gear.total, gear.fixed = gear.total + delta, gear.fixed + safe end
            prev.missing[k], changed = nil, true
        end
    end
    if changed then commitRunValue(prev) end
end

local function addLateRoll(run, entry, qty)
    if run.pendingCount == 0 then run.countedCopper = run.copper end
    if entry.pendingQualityCheck then
        run.pendingCount = run.pendingCount + qty
        deferPrice(run, entry, qty)
    else
        local fixed, est = splitValue(entry, qty)
        ns.RunReview.RememberMissing(run, entry.key, entry, qty)
        run.copper, run.confirmed = run.copper + fixed + est, run.confirmed + fixed
        commitRunValue(run)
    end
end

-- A pending drop may still belong to the live session, a finished run and/or
-- committed lifetime totals. Each snapshot receives its own value exactly once.
local function resolveDeferred(dst, itemID)
    local pending = type(dst) == "table" and dst.pendingItems
    if not pending then return false end
    local resolved = false
    local refresh = itemID ~= nil
    for i = #pending, 1, -1 do
        local p = pending[i]
        if not itemID or p.id == itemID then
            local unit, source, _, _, _, meta = ns.Prices.Evaluate(p.link, p.id, refresh, nil, p.canDisenchant, p.ambiguousVariant)
            if meta then
                resolved = true
                if p.forcedVendor then unit, source = meta.sellPrice, "VND" end
                local included = meetsQualityFilter(p.id, meta.quality, p.minQuality)
                local value = included and unit * p.count or 0
                local vendor = source == "VND" and value or 0
                if dst.zones then
                    local field = source == "VND" and "vendorCopper" or "ahEstCopper"
                    dst[field] = (dst[field] or 0) + value
                    local z = dst.zones[p.zoneKey]
                    if z then z[field] = (z[field] or 0) + value end
                elseif dst.duration then
                    if included and not p.forcedVendor then
                        local entry = ns.db.session.items[p.key]
                        if entry and dst.ledger == ns.db.sessionSerial then
                            ns.RunReview.RememberMissing(dst, p.key, entry, p.count)
                        end
                    end
                    dst.copper = dst.copper + value
                    dst.confirmed = dst.confirmed + vendor
                    if (COMBINE_INPUT_ITEMS[p.id] or needsLooter(meta, p.link, p.id)) and p.key and value > 0 then
                        dst.combineValues = dst.combineValues or {}
                        local rec = dst.combineValues[p.key]
                        if rec then
                            rec.count = rec.count + p.count
                            rec.total = rec.total + value
                            rec.fixed = rec.fixed + vendor
                        else
                            dst.combineValues[p.key] = { count = p.count, total = value, fixed = vendor }
                        end
                    end
                else
                    dst.frozenItemCopper = dst.frozenItemCopper + value
                    dst.frozenVendorCopper = dst.frozenVendorCopper + vendor
                end
                dst.pendingCount = dst.pendingCount - p.count
                table.remove(pending, i)
            elseif p.id then
                pendingItemLoads[p.id] = true
            end
        end
    end
    if #pending == 0 then
        dst.pendingItems = nil
        if dst.duration then commitRunValue(dst) end
    end
    return resolved
end

local function resolveSnapshots(itemID)
    local changed = resolveDeferred(ns.db.lifetime, itemID)
    if resolveDeferred(ns.db.run, itemID) then changed = true end
    if ns.db.parkedRuns then
        for _, r in pairs(ns.db.parkedRuns) do
            if resolveDeferred(r, itemID) then changed = true end
        end
    end
    for _, slot in ipairs(ns.db.lockouts) do
        if resolveDeferred(slot.partial, itemID) then changed = true end
    end
    local hist = ns.db.runHistory
    for i = 1, #hist do
        if resolveDeferred(hist[i], itemID) then changed = true end
    end
    return changed
end

-- A left click changes the displayed estimate only. Keep the automatic
-- decision current for a later session reset on a different character.
local function sessionPrice(entry, link, id, scan, canDE, refresh)
    local value, source, _, stale, rate, meta, quote =
        ns.Prices.Evaluate(link, id, refresh == true, scan, canDE, entry and entry.ambiguousVariant)
    if entry and entry.forcedVendor and meta and not (quote and quote.priceRule) then
        entry.autoVendor = source == "VND" and not stale
        return meta.sellPrice or 0, "VND", false, nil, meta, quote
    end
    return value, source, stale, rate, meta, quote
end

function Tracker.RevalueAllItems(pendingOnly, itemID)
    local s = ensureSession()
    local looter = s.looters and s.looters[ns.CharKey()]
    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    local toRemove
    local changed = not pendingOnly
    local scan = not pendingOnly and {} or nil
    local refresh = (pendingOnly and itemID ~= nil) and true or false
    local canInc = pendingOnly
        and type(s.vendorCopper) == "number" and type(s.ahEstCopper) == "number"
        and type(s.pendingCount) == "number" and type(s.valuedSalesCopper) == "number"
        and type(s.demonicRuneCount) == "number" and type(s.demonicRuneCopper) == "number"
    local changedKey, changedKeys
    for key, entry in pairs(s.items) do
        local waiting = entry.pendingQualityCheck or entry.pendingDropAlertQty or entry.pendingRevalue
        -- Filtered drops stay out of the totals but still need evidence
        -- of earlier prices before the merchant can review them.
        if ns.LootIdentity.LootedCount(entry) > 0 and (not pendingOnly or (waiting and (not itemID or entry.id == itemID))) then
            local oldFixed, oldEst, oldRecv, oldPending, oldRC, oldRV = 0, 0, 0, 0, 0, 0
            if canInc then
                if entry.pendingQualityCheck then
                    oldPending = entry.count or 0
                else
                    oldFixed, oldEst, oldRecv = splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
                    oldRC, oldRV = demonicRunePart(entry, oldEst)
                end
            end
            if looter and entry.looter == looter then entry.canDisenchant = ns.Disenchant.IsEnchanter() end
            local unitVal, src, stale, saleRate, meta, quote =
                sessionPrice(entry, entry.link, entry.id, scan, entry.canDisenchant, refresh)
            rememberPriceData(s, entry, meta)
            if meta then
                changed = true
                if quote and quote.priceRule and entry.forcedVendor then
                    entry.forcedVendor, entry.autoVendor = nil, nil
                end
                entry.name, entry.quality, entry.icon = meta.name, meta.quality, meta.icon
                entry.unitValue, entry.source, entry.stale, entry.saleRate = unitVal, src, stale, saleRate
                if quote then ns.Prices.RememberQuotes(entry, quote) end
                if entry.pendingQualityCheck and not meetsQualityFilter(entry.id, meta.quality, minQ) then
                    if not toRemove then toRemove = {} end
                    toRemove[#toRemove + 1] = key
                    canInc = false
                else
                    entry.pendingQualityCheck = nil
                    if canInc then
                        local newFixed, newEst, newRecv = splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
                        local newRC, newRV = demonicRunePart(entry, newEst)
                        entry.totalValue = newFixed + newEst
                        s.vendorCopper = s.vendorCopper + (newFixed - oldFixed)
                        s.ahEstCopper = s.ahEstCopper + (newEst - oldEst)
                        s.valuedSalesCopper = s.valuedSalesCopper + (newRecv - oldRecv)
                        s.itemCopper = s.vendorCopper + s.ahEstCopper
                        s.pendingCount = s.pendingCount - oldPending
                        s.demonicRuneCount = s.demonicRuneCount + (newRC - oldRC)
                        s.demonicRuneCopper = s.demonicRuneCopper + (newRV - oldRV)
                        if not changedKey then
                            changedKey = key
                        else
                            if not changedKeys then changedKeys = { [changedKey] = true } end
                            changedKeys[key] = true
                        end
                    end
                    if entry.pendingDropAlertQty then
                        local q = entry.pendingDropAlertQty
                        entry.pendingDropAlertQty = nil
                        local eRule = ns.Prices.GetEntryRule(entry)
                        if not entry.forcedVendor and not (eRule and eRule.mode == "vendor") then
                            maybeEmitBigDrop(entry.name, entry.quality, entry.icon, q, unitVal * q, src)
                        end
                    end
                end
            end
        end
    end
    if toRemove then
        for i = 1, #toRemove do
            Tracker.RemoveItem(toRemove[i], true)
        end
    end
    if changed then
        settleVisit(ns.db.run)
        if canInc then
            for i = 1, #s.recent do
                local r = s.recent[i]
                if (changedKeys and changedKeys[r.key]) or r.key == changedKey then
                    local entry = s.items[r.key]
                    if entry then
                        r.name = entry.name
                        r.quality = entry.quality
                        r.icon = entry.icon
                        updateRecentPrice(r, entry)
                    end
                end
            end
            if ns.db.run then ns.db.run.liveItems = nil end
            if ns.db.parkedRuns then
                for _, run in pairs(ns.db.parkedRuns) do run.liveItems = nil end
            end
        else
            for i = 1, #s.recent do
                local r = s.recent[i]
                local entry = s.items[r.key]
                if entry then
                    r.name = entry.name
                    r.quality = entry.quality
                    r.icon = entry.icon
                    updateRecentPrice(r, entry)
                end
            end
            recomputeItemTotal(s)
        end
        perf.sortedDirty = true
    end
    local snapChanged = resolveSnapshots(itemID)
    if changed or snapChanged or toRemove then
        if pendingOnly then ns.Emit("SESSION_ITEMS_CHANGED") end
        emitTrackerUpdated()
    end
end

local function runSerial(s, run)
    if not run.lootSerial then
        s.lootSerial = (s.lootSerial or 0) + 1
        run.lootSerial = s.lootSerial
    end
    return run.lootSerial
end

-- A loading screen may report a dungeon before its ID. Account for the
-- actual loot immediately (including the original bag match deadline).
-- Until the map settles it belongs only to the session, never the old run.
function Tracker.HoldMapActivity(doorOnly)
    local s = ensureSession()
    -- The reset alt may have parked the shared session in town. WoW can
    -- already confirm a dungeon pull before the map number is available.
    local dungeon, _, kind = isInFarmInstance()
    if not dungeon and not s.running and not s.startedAt then
        pendingMap = nil
        return
    end
    if isBetweenFarms(s) and dungeon and not isPlayerResting() and not isPlayerAFK() then
        Tracker.StartSession()
    end
    if not pendingMap then
        local now = ns.Now()
        -- An unreadable instance state may have kept the previous spot
        -- active. Close it once before timing the unresolved interval.
        pendingMap = {
            previousZone = s.activeZoneKey, since = now, items = {}, rawCopper = 0, measured = s.running,
            sessionElapsed = Tracker.GetElapsed(now),
            -- A saved clock has not resumed yet. An active clock already
            -- includes the interval before the player's first quiet pause.
            countingRun = ns.db.run and ns.db.run.resumedAt and ns.db.run,
        }
        flushActiveZoneTime(s, now)
    end
    pendingMap.doorOnly = doorOnly
    if dungeon then
        pendingMap.dungeon = true
        if ns.db.hud.autoStart and not s.startedAt and not s.running and not s.autoPauseReason then
            pendingMap.auto = true
            pendingMap.kind = kind
        end
    end
    if not s.running and (s.startedAt or s.autoPauseReason) then
        pendingMap.missedActivity = true
        pendingMap.pausedAt = pendingMap.pausedAt or pendingMap.since
    end
end

-- Only a fresh auto-start needs to remember the door before the first
-- pull. An empty name can fill in later, a different dungeon cannot.
function Tracker.ObserveMap(id, name, kind)
    if not ns.PlainStr(kind) or (kind ~= "party" and kind ~= "raid") then kind = nil end
    if name == "" or name == "Instance" then name = nil end
    if pendingMap and pendingMap.auto and ((pendingMap.kind and pendingMap.kind ~= kind)
        or (pendingMap.name and name and pendingMap.name ~= name)) then
        pendingMap = nil
    end
    if not pendingMap and kind and (not id or id <= 0) and ns.db.hud.autoStart then
        local s = ensureSession()
        if not s.startedAt and not s.running and not s.autoPauseReason then Tracker.HoldMapActivity(true) end
    end
    if pendingMap and pendingMap.auto then
        pendingMap.kind, pendingMap.name = kind, name or pendingMap.name
    end
end

function Tracker.PendingMapStart()
    return pendingMap and pendingMap.since
end

function Tracker.PendingVisit()
    return pendingMap
end

function Tracker.ClearPendingMap()
    pendingMap = nil
end

-- Assign the unresolved interval once. A quiet pause must not charge
-- time to either clock, even when the map finishes loading mid-pause.
local function resolveMapTime(s, pending, zone, name, run)
    local now = ns.Now()
    local elapsed = math.max(0, (pending.pausedAt or now) - pending.since - (pending.pausedSec or 0))
    -- Ready can already time the run. Only intervals measured by the
    -- gold session count towards the spot, including a start mid-load.
    local active = math.max(0, Tracker.GetElapsed(now) - pending.sessionElapsed)
    if s.running then
        switchActiveZone(s, now - active, zone, name, run ~= nil)
    elseif active > 0 then
        recordZoneMeta(s, zone, name, run ~= nil)
        s.zoneElapsed[zone] = (s.zoneElapsed[zone] or 0) + active
    end
    if not run then return end
    if run.resumedAt == pending.since then
        run.resumedAt = now - elapsed
    elseif run.sessionPaused and pending.countingRun ~= run then
        run.elapsed = (run.elapsed or 0) + elapsed
    end
    if not run.hadActivity and not run.continuation then run.measured = pending.measured end
    if not pending.doorOnly then run.hadActivity = true end
    if pending.missedActivity then run.missedActivity = true end
    if not pending.measured or run.missedActivity then run.measured = false end
end

function Tracker.ResolveMap(id, name)
    local pending = pendingMap
    pendingMap = nil
    if not pending then return end
    local s = ensureSession()
    local zone, run
    if id then
        run = ns.db.run
        if not run or run.instanceID ~= id or run.corpsePaused then return end
        zone = "inst:" .. id
        if pending.started and s.running then
            s.startedAt = min(s.startedAt, pending.since)
            s.resumedAt = min(s.resumedAt, pending.since)
            s.rawCopper = s.rawCopper + (pending.coins or 0)
            pending.rawCopper = pending.rawCopper + (pending.coins or 0)
            pending.measured = true
            for _, item in ipairs(pending.drops or {}) do
                -- Replaying the chat value must never renew permission to sell a bag item.
                Tracker.AddLootedItem(item.link, item.id, item.qty, nil, false, true)
            end
        end
        if pending.bosses then
            run.bosses = run.bosses or {}
            for boss, label in pairs(pending.bosses) do run.bosses[boss] = label end
            run.lastBoss = pending.lastBoss
        end
    else
        -- A transient read failure while farming outside must not stop
        -- the spot clock. Do not assign a bounced transfer to a new spot.
        zone, name = currentFarmZone()
        if not zone or pending.previousZone ~= zone or pending.dungeon then
            switchActiveZone(s, ns.Now())
            return
        end
    end
    resolveMapTime(s, pending, zone, name, run)
    if pending.rawCopper > 0 then
        s.zoneRaw[zone] = (s.zoneRaw[zone] or 0) + pending.rawCopper
        if run then run.rawCopper = (run.rawCopper or 0) + pending.rawCopper end
    end
    if pending.lootSerial then
        local from = pending.lootSerial
        local to = run and (run.lootSerial or from)
        if run then
            run.lootSerial = to
            run.items = run.items or {}
            run.liveItems = nil
        end
        for key, count in pairs(pending.items) do
            local entry = s.items[key]
            if entry and entry.count > 0 then
                count = math.min(count, entry.count)
                entry.zoneCounts[zone] = (entry.zoneCounts[zone] or 0) + count
                if run then run.items[key] = (run.items[key] or 0) + count end
            end
        end
        for _, row in ipairs(s.recent) do
            if row.run == from then row.zone, row.run = zone, to end
        end
        ns.LootIdentity.AssignMap(from, zone, to)
    end
    emitTrackerUpdated()
end

function Tracker.AddLootedItem(itemLink, itemID, qty, followup, isPushed, valueOnly)
    if not ns.PlainNum(qty) or qty <= 0 then return end
    local s = ensureSession()
    if followup and followup.session ~= s then return end
    if not s.running and not (followup and (isBetweenFarms(s) or followup.disenchant or followup.combine)) then return end
    clearAutoStart()

    local key = Tracker.LootKey(itemLink, itemID)
    if not key then return end
    local existing = s.items[key]
    if existing and existing.legacyLoot and needsLooter(nil, itemLink, itemID) then
        -- No trustworthy owner on the old gear. The next actual receipt
        -- gets its own character and profession, in either bag/chat order.
        if not existing.ambiguousVariant then existing.variantKey = key end
        moveLegacyRow(s, existing, key .. "@legacy")
        existing = nil
    end
    local unitVal, src, stale, saleRate, meta, quote = sessionPrice(existing, itemLink, itemID)

    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    if existing and existing.pendingQualityCheck and meta then
        Tracker.RevalueAllItems(true, itemID)
    elseif existing and not meta and not existing.pendingQualityCheck then
        -- A cold item cache after relog must not zero out an already priced stack.
        unitVal, src, stale, saleRate = existing.unitValue, existing.source, existing.stale, existing.saleRate
    end
    local now = ns.Now()
    local zk, activeRun = lootDestination(s, followup, isPushed)
    if followup and followup == openLoot then followup.credited = true end
    local entry = existing
    if not entry then
        entry = {
            key = key,
            link = itemLink,
            id = itemID,
            name = (meta and meta.name) or linkName(itemLink) or ("Item #" .. tostring(itemID or "?")),
            quality = (meta and meta.quality) or 1,
            icon = meta and meta.icon or nil,
            count = 0,
            unitValue = unitVal,
            totalValue = 0,
            source = src,
            stale = stale,
            saleRate = saleRate,
            lastAt = now,
            zoneCounts = {},
            pendingQualityCheck = (meta == nil) and true or nil,
        }
        if needsLooter(meta, itemLink, itemID) then
            rememberLooter(s, entry, ns.CharKey(), ns.Disenchant.IsEnchanter())
        end
        s.items[key] = entry
        countCombineRow(itemID, 1)
    end
    if not existing or itemLink ~= entry.link then checkRuleVariant(entry, itemLink, meta) end
    rememberPriceData(s, entry, meta)
    -- A quest reward can arrive via PUSHED anywhere. Keep the session
    -- value, but it proves neither a dungeon visit nor permission to sell.
    local serial = followup and followup.run or (activeRun and runSerial(s, activeRun))
    if meta and not meetsQualityFilter(itemID, meta.quality, minQ) then
        entry.filteredCount = (entry.filteredCount or 0) + qty
        if entry.count == 0 then
            entry.quality, entry.unitValue, entry.source, entry.stale = meta.quality, unitVal, src, stale
        end
        if quote then ns.Prices.RememberQuotes(entry, quote) end
        if not isPushed and not valueOnly and ns.LootIdentity.OnLoot(s, key, qty, zk, serial, true, followup) then
            ns.Emit("SESSION_ITEMS_CHANGED")
        end
        return
    end
    if type(entry.zoneCounts) ~= "table" then
        entry.zoneCounts = {}
        if entry.zoneKey and entry.count > 0 then entry.zoneCounts[entry.zoneKey] = entry.count end
    end
    if zk then entry.zoneCounts[zk] = (entry.zoneCounts[zk] or 0) + qty end
    local oldCount = entry.count or 0
    local prevUnitVal, prevSrc, prevPending = entry.unitValue, entry.source, entry.pendingQualityCheck
    local oldFixed, oldEst, oldPending, oldRuneCount, oldRuneCopper = 0, 0, 0, 0, 0
    if existing and oldCount > 0 then
        if prevPending then
            oldPending = oldCount
        else
            oldFixed, oldEst = splitValue(entry, oldCount, entry.soldCount, entry.soldCopper)
            oldRuneCount, oldRuneCopper = demonicRunePart(entry, oldEst)
        end
    end
    if not meta and itemID then
        pendingItemLoads[itemID] = true
        entry.pendingDropAlertQty = (entry.pendingDropAlertQty or 0) + qty
    end
    entry.count = oldCount + qty
    entry.unitValue = unitVal
    if quote then ns.Prices.RememberQuotes(entry, quote) end
    entry.source = src
    if entry.missingVisit and not entry.missingPrice then
        settleVisit(ns.db.run, key)
    end
    entry.stale = stale
    entry.saleRate = saleRate
    entry.lastAt = now
    s.dropSerial = (s.dropSerial or 0) + 1
    entry.lastSerial = s.dropSerial
    perf.latestDirty = true

    table.insert(s.recent, 1, {
        key = key,
        run = serial,
        zone = zk,
        link = entry.link,
        name = entry.name,
        quality = entry.quality,
        icon = entry.icon,
        qty = qty,
        unitValue = unitVal,
        totalValue = unitVal * qty,
        source = src,
        at = now,
    })
    while #s.recent > MAX_RECENT do
        table.remove(s.recent)
    end

    local priceSame = (not existing) or (prevUnitVal == unitVal and prevSrc == src and prevPending == entry.pendingQualityCheck)
    if type(s.vendorCopper) == "number" and type(s.ahEstCopper) == "number" and type(s.pendingCount) == "number"
        and type(s.demonicRuneCount) == "number" and type(s.demonicRuneCopper) == "number" then
        local newFixed, newEst, newPending, newRuneCount, newRuneCopper = 0, 0, 0, 0, 0
        if entry.pendingQualityCheck then
            newPending = entry.count
            entry.totalValue = entry.unitValue * entry.count
        else
            newFixed, newEst = splitValue(entry, entry.count, entry.soldCount, entry.soldCopper)
            entry.totalValue = newFixed + newEst
            newRuneCount, newRuneCopper = demonicRunePart(entry, newEst)
        end
        s.vendorCopper = s.vendorCopper + (newFixed - oldFixed)
        s.ahEstCopper = s.ahEstCopper + (newEst - oldEst)
        s.demonicRuneCount = s.demonicRuneCount + (newRuneCount - oldRuneCount)
        s.demonicRuneCopper = s.demonicRuneCopper + (newRuneCopper - oldRuneCopper)
        s.itemCopper = s.vendorCopper + s.ahEstCopper
        s.pendingCount = s.pendingCount + (newPending - oldPending)
        if not priceSame then
            for _, row in ipairs(s.recent) do
                if row.key == key then updateRecentPrice(row, entry) end
            end
            if ns.db.run then ns.db.run.liveItems = nil end
            if ns.db.parkedRuns then
                for _, run in pairs(ns.db.parkedRuns) do run.liveItems = nil end
            end
        elseif activeRun and activeRun ~= ns.db.run and ns.db.run then
            ns.db.run.liveItems = nil
        end
    else
        recomputeItemTotal(s)
        priceSame = false
    end
    if activeRun then
        if type(activeRun.items) ~= "table" then activeRun.items = {} end
        local oldRunCnt = activeRun.items[key] or 0
        local newRunCnt = oldRunCnt + qty
        activeRun.items[key] = newRunCnt
        if priceSame and activeRun == ns.db.run and activeRun.liveItems ~= nil then
            if entry.pendingQualityCheck then
                activeRun.livePending = (activeRun.livePending or 0) + qty
            else
                local sale = activeRun.sold and activeRun.sold[key]
                local oldF, oldE = splitValue(entry, oldRunCnt, sale and sale.count, sale and sale.copper)
                local newF, newE = splitValue(entry, newRunCnt, sale and sale.count, sale and sale.copper)
                activeRun.liveItems = activeRun.liveItems + (newF + newE - oldF - oldE)
                activeRun.liveVendor = activeRun.liveVendor + (newF - oldF)
            end
        else
            activeRun.liveItems = nil
        end
    elseif followup and followup.finished then
        addLateRoll(followup.finished, entry, qty)
    end
    if not perf.sortedDirty and perf.sortedSession == s then
        local arr = perf.sorted
        local idx
        if existing and oldCount > 0 then
            for i = 1, #arr do
                if arr[i] == entry then idx = i; break end
            end
            if not idx then perf.sortedDirty = true end
        else
            idx = #arr + 1
            arr[idx] = entry
        end
        if idx then
            while idx > 1 and sortItemsByValue(arr[idx], arr[idx - 1]) do
                arr[idx], arr[idx - 1] = arr[idx - 1], arr[idx]
                idx = idx - 1
            end
            local n = #arr
            while idx < n and sortItemsByValue(arr[idx + 1], arr[idx]) do
                arr[idx], arr[idx + 1] = arr[idx + 1], arr[idx]
                idx = idx + 1
            end
        end
    end
    if not followup and not isPushed then Tracker.MarkRunActivity() end
    local entryRule = ns.Prices.GetEntryRule(entry)
    local isVndRule = entryRule and entryRule.mode == "vendor"
    if meta and not isVndRule and not (existing and existing.forcedVendor) then
        maybeEmitBigDrop(entry.name, entry.quality, entry.icon, qty, unitVal * qty, src)
    end
    -- Most loot messages precede a single delayed bag event. Nothing in
    -- the bags can be acted on yet unless the matching slot arrived first.
    if not isPushed and not valueOnly and ns.LootIdentity.OnLoot(s, key, qty, zk, serial, nil, followup) then
        ns.Emit("SESSION_ITEMS_CHANGED")
    end
    ns.Emit("LOOT_ADDED", entry, qty)
    emitTrackerUpdated()
end

local function monoNow()
    if type(GetTime) == "function" then
        local ok, t = pcall(GetTime)
        if ok and ns.PlainNum(t) then return t end
    end
    return ns.Now()
end

local function isNonFarmUIActive()
    return inMerchant or inTrade or inMail or inBank or inAuction or (monoNow() < blockPushedUntil)
end

local function checkConsumablesDiff()
    local s = ensureSession()
    if not s.running or not ns.db.prices.deductConsumables then
        consumableSnap = nil
        return false
    end
    if isNonFarmUIActive() then
        -- Transfers can change the whole inventory. A partial read must
        -- invalidate this baseline, or a deposit can look like a drink.
        consumableSnap = scanConsumables()
        return false
    end
    if not consumableSnap then
        consumableSnap = scanConsumables()
        return false
    end
    -- Keep the previous counts through a loading screen. Missing identities
    -- alone still permit the live slot fallback in scanConsumables.
    if not ns.LootIdentity.HasCurrentBagScan() then return false end
    local cur = scanConsumables()
    if not cur then return false end
    -- A slot can disappear before WoW confirms the item's location.
    -- Wait for that particular sale without suppressing other costs.
    local sales = ns.BagActions.GetPendingSales()
    if sales then
        for guid, item in pairs(sales) do
            local prev, rec = consumableSnap[item.id], cur[item.id]
            if prev and prev.sales and prev.sales[guid] and not (rec and rec.sales and rec.sales[guid]) then
                cur[item.id] = prev
            end
        end
    end
    local added = 0
    for id, prev in pairs(consumableSnap) do
        local curRec = cur[id]
        local curCount = curRec and curRec.count or 0
        if prev.count > curCount then
            local used = prev.count - curCount
            local unitVal, _, _, _, _, meta = ns.Prices.Evaluate(prev.link, id)
            if not meta then
                meta = ns.Prices.GetItemMeta(prev.link, id)
            end
            local sellPrice = (meta and meta.sellPrice) or 0
            local isGray = (meta and meta.quality == 0)
            local isBoundOrBoP = prev.isBound or (meta and meta.bindType == 1)
            if ns.PlainNum(unitVal) and unitVal > 0 and not isGray and not (sellPrice == 0 and isBoundOrBoP) then
                added = added + math.floor(used * unitVal + 0.5)
            end
        end
    end
    consumableSnap = cur
    if added > 0 then
        s.consumableCopper = (s.consumableCopper or 0) + added
        return true
    end
    return false
end

local function canAutoResumeOnLoot(s)
    if not (ns.db and ns.db.hud and ns.db.hud.autoPauseIdle == true) then
        return false
    end
    if s.autoPauseReason == nil then
        return false
    end
    -- Never auto-resume while the idle/city condition is still active (e.g. opening clams or DE in town).
    if isPlayerInCityOrResting() or isPlayerAFK() then
        return false
    end
    -- A clam of your own is no drop.
    if s.autoPauseReason == "loot" and ns.Lockouts.IsItemLoot() then return false end
    -- A mob on the way to the next dungeon doesn't start a dungeon session.
    return not (s.inDungeon and isInFarmInstance() == false)
end

-- Loot can arrive before the AFK flag clears. Outside the dungeon nothing resumes then, but a roll from the
-- last run still has to find its session.
local function settleAfk(s)
    if s.autoPauseReason == "afk" and not isPlayerAFK() and isInFarmInstance() == false then
        Tracker.CheckIdleAutoPause(false)
    end
end

local function evaluateStandaloneDropAlert(itemLink, itemID, qty)
    if not (ns.db and ns.db.hud and ns.db.hud.dropAlert == true) then return end
    if itemID and ns.Prices.IsVendorValued(itemID, Tracker.ItemKey(itemLink, itemID)) then return end
    local unitVal, src, _, _, _, meta = ns.Prices.Evaluate(itemLink, itemID)
    if not meta then
        if itemID then
            local now = monoNow()
            local prev = pendingStandaloneAlerts[itemID]
            if prev and (now - prev.at) <= 60 then
                prev.qty = (prev.qty or 0) + qty
                prev.link = itemLink or prev.link
                prev.at = now
            else
                pendingStandaloneAlerts[itemID] = { link = itemLink, qty = qty, at = now }
            end
        end
        return
    end
    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    if not meetsQualityFilter(itemID, meta.quality, minQ) then return end
    maybeEmitBigDrop(meta.name, meta.quality, meta.icon, qty, unitVal * qty, src)
end

-- The clock stays paused in town. Only a container opened from this
-- session's verified HUD target or an actual outstanding dungeon roll may
-- finish there. A time window on its own is never evidence of a drop.
function Tracker.ContainerOpened(pending, autoLoot)
    local s, now = ns.db.session, ns.Now()
    if pending and pending.session == s and pending.origin and now >= pending.at and now - pending.at <= 3
        and (s.running or isBetweenFarms(s)) and not ns.LootIdentity.Blocked() then
        -- Keep a single receipt for the chat and the bag update. Manual
        -- loot stays open until the player closes or replaces that window.
        pending.zone, pending.run = pending.origin.zone, pending.origin.run
        pending.expires = ns.Plain(autoLoot) and autoLoot == false and math.huge or now + 30
        openLoot = pending
        return true
    end
end

local function closeContainer()
    if not openLoot then return end
    -- The bag can still be locked when the loot window disappears.
    openLoot.closedAt = ns.Now()
    openLoot = nil
end

local function liveContainer(s, now)
    if openLoot and openLoot.session == s and openLoot.expires >= now and not ns.LootIdentity.Blocked() then
        return openLoot
    end
end

-- START_LOOT_ROLL gives milliseconds. Leave a short grace period for the
-- winning chat line, even if the group finished ahead of the timer.
local ROLL_GRACE = 3
local function watchRoll(_, id, rollTime, handle)
    local s, run = ns.db.session, ns.db.run
    if not ns.PlainNum(id) then return end
    rolls[id] = nil
    if not (s and s.running and run and ns.PlainNum(rollTime) and rollTime >= 0 and GetLootRollItemLink) then return end
    local ok, link = pcall(GetLootRollItemLink, id)
    if not ok or not ns.PlainStr(link) or not link:find("|Hitem:", 1, true) then return end
    local quantity
    if type(GetLootRollItemInfo) == "function" then
        local read, _, _, count = pcall(GetLootRollItemInfo, id)
        if read and ns.PlainNum(count) and count > 0 then quantity = count end
    end
    local now = ns.Now()
    for token, roll in pairs(rolls) do if roll.expires < now then rolls[token] = nil end end
    rolls[id] = {
        session = s, key = Tracker.LootKey(link), zone = "inst:" .. run.key,
        run = runSerial(s, run), roll = true, expires = now + rollTime / 1000 + ROLL_GRACE,
        handle = ns.PlainNum(handle) and handle or nil, quantity = quantity,
    }
end

-- The win identifies the source, not a second drop. Only the matching
-- self-loot line books it. Prefer confirmed wins to the contents of an
-- open bag item, and never infer an unknown stack size from chat alone.
local function matchingRoll(s, key, qty, confirming, confirmedOnly)
    local now, best = ns.Now()
    for token, roll in pairs(rolls) do
        if roll.expires < now then
            rolls[token] = nil
        elseif roll.session == s and roll.key == key and (not confirming or not roll.won)
            and (not confirmedOnly or roll.won)
            and (roll.quantity == qty or (not roll.quantity and (confirming or qty == 1))) then
            local chosen = rolls[best]
            if not chosen or (roll.won and not chosen.won)
                or (roll.won == chosen.won and token < best) then best = token end
        end
    end
    if best then return rolls[best], best end
end

local function rollWon(_, link, qty)
    if not next(rolls) or not ns.PlainStr(link) or not ns.PlainNum(qty) or qty <= 0 then return end
    local roll = matchingRoll(ns.db.session, Tracker.LootKey(link), qty, true)
    if roll then roll.won, roll.quantity = true, qty end
end

local function rollsComplete(_, handle)
    if not ns.PlainNum(handle) then return end
    local limit = ns.Now() + ROLL_GRACE
    for _, roll in pairs(rolls) do
        if roll.handle == handle then roll.expires = math.min(roll.expires, limit) end
    end
end

function Tracker.AwaitingLoot(s, key, rollOnly)
    if not rollOnly and ns.Disenchant.AwaitingMaterial(s, key) then return true end
    if not rollOnly and pendingCombine and pendingCombine.session == s and monoNow() <= pendingCombine.expires
        and (not key or tonumber(key:match("^item:(%d+)")) == pendingCombine.resultID) then
        return true
    end
    if not s.running and not isBetweenFarms(s) then return false end
    local now = ns.Now()
    if not rollOnly and liveContainer(s, now) then return true end
    for token, roll in pairs(rolls) do
        if roll.expires < now then rolls[token] = nil
        elseif roll.session == s and (not key or key == roll.key) then return true end
    end
    return false
end

local function scanInventoryItem(itemID)
    if not C_Container or type(C_Container.GetContainerItemInfo) ~= "function" then return nil, nil end
    local count, foundLink = 0, nil
    local lastBag = (ns.LootIdentity and ns.LootIdentity.LastBag) or tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, lastBag do
        local slots = ns.LootIdentity and ns.LootIdentity.BagSize and ns.LootIdentity.BagSize(bag)
        if not ns.PlainNum(slots) then return nil, nil end
        local empty = 0
        for slot = 1, slots do
            local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if not okI or ns.IsSecret(info) then return nil, nil end
            if info then
                if not ns.LootIdentity.Readable(info) then
                    local okID, cid = pcall(C_Container.GetContainerItemID, bag, slot)
                    if not okID or not ns.PlainNum(cid) or cid == itemID then return nil, nil end
                elseif info.itemID == itemID then
                    count = count + (info.stackCount or 1)
                    if not foundLink and ns.PlainStr(info.hyperlink) then foundLink = info.hyperlink end
                end
            else
                empty = empty + 1
            end
        end
        if slots > 0 and type(C_Container.GetContainerNumFreeSlots) == "function" then
            local okF, free = pcall(C_Container.GetContainerNumFreeSlots, bag)
            if not okF or not ns.PlainNum(free) or free ~= empty then return nil, nil end
        end
    end
    if type(GetInventoryItemID) == "function" then
        local firstSlot = tonumber(INVSLOT_FIRST_EQUIPPED) or 1
        local lastSlot = tonumber(INVSLOT_LAST_EQUIPPED) or 19
        for slot = firstSlot, lastSlot do
            local okE, eqID = pcall(GetInventoryItemID, "player", slot)
            if not okE or ns.IsSecret(eqID) then return nil, nil end
            if eqID == itemID then count = count + 1 end
        end
    end
    return count, foundLink
end

local function reconstructItemOrigin(s, key, entry, need)
    for i = 1, #s.recent do
        local row = s.recent[i]
        if row.key == key and (row.qty or 1) > (row.soldCount or 0) then
            return { zone = row.zone, run = row.run }
        end
    end
    local activeRun = ns.db and ns.db.run
    if activeRun and activeRun.items and (activeRun.items[key] or 0) >= need then
        return { zone = activeRun.key and ("inst:" .. activeRun.key) or nil, run = activeRun.lootSerial }
    end
    if pendingMap and pendingMap.items and (pendingMap.items[key] or 0) >= need then
        return { zone = nil, run = pendingMap.lootSerial }
    end
    if type(entry.zoneCounts) == "table" then
        local bestZone
        for zk, cnt in pairs(entry.zoneCounts) do
            if cnt and cnt > 0 then
                local bestInst = bestZone and bestZone:match("^inst:") ~= nil
                local curInst = zk:match("^inst:") ~= nil
                if not bestZone or (curInst and not bestInst) or (curInst == bestInst and zk < bestZone) then
                    bestZone = zk
                end
            end
        end
        if bestZone then return { zone = bestZone } end
    end
    if (entry.filteredCount or 0) >= need and (entry.count or 0) == 0 then
        return { filtered = need }
    end
    return nil
end

local function matchCombineInputs(s, recipe, qty, preferSnapshot)
    if not s or not recipe or type(recipe.inputs) ~= "table" or not ns.PlainNum(qty) or qty <= 0 then return nil end
    if preferSnapshot and qty == 1 and #preferSnapshot == #recipe.inputs then
        local reserved, ok = {}, true
        for i = 1, #preferSnapshot do
            local m = preferSnapshot[i]
            local entry = m and m.key and s.items[m.key]
            local avail = entry and (ns.LootIdentity.LootedCount(entry) - (reserved[m.key] or 0)) or 0
            if not entry or entry.id ~= m.id or avail < m.qty then
                ok = false
                break
            end
            reserved[m.key] = (reserved[m.key] or 0) + m.qty
        end
        if ok then return preferSnapshot end
    end

    local char = ns.CharKey()
    local myLooter = s.looters and s.looters[char]
    local approved = s.lootGuids and s.lootGuids[char]
    local equippedApproved = s.combineEquipped and s.combineEquipped[char]
    local activeRun = ns.db and ns.db.run
    local activeSerial = activeRun and activeRun.lootSerial
    local reserved, matches = {}, {}

    for i = 1, #recipe.inputs do
        local inp = recipe.inputs[i]
        local compID = inp.id
        local need = (inp.qty or 1) * qty
        local chosen = nil

        local bestGuid, bestRec
        local function scanLedger(ledger)
            if type(ledger) ~= "table" then return end
            for guid, rec in pairs(ledger) do
                if type(rec) == "table" and rec.key and (rec.count or 0) >= need then
                    local entry = s.items[rec.key]
                    local avail = entry and (ns.LootIdentity.LootedCount(entry) - (reserved[rec.key] or 0)) or 0
                    if entry and entry.id == compID and avail >= need then
                        local bestActive = bestRec and activeSerial and bestRec.run == activeSerial
                        local curActive = activeSerial and rec.run == activeSerial
                        if not bestRec or (curActive and not bestActive)
                            or (curActive == bestActive and tostring(guid) < tostring(bestGuid)) then
                            bestGuid, bestRec = guid, rec
                        end
                    end
                end
            end
        end
        scanLedger(approved)
        if not bestRec and compID == recipe.useItemID then scanLedger(equippedApproved) end
        if bestRec then
            chosen = {
                id = compID,
                key = bestRec.key,
                qty = need,
                origin = {
                    zone = bestRec.zone,
                    run = bestRec.run,
                    trimmed = bestRec.trimmed,
                    filtered = bestRec.filtered,
                    parts = bestRec.parts,
                },
            }
        end

        if not chosen then
            local bestKey, bestEntry
            for key, entry in pairs(s.items) do
                if type(entry) == "table" and entry.id == compID
                    and (entry.looter == nil or (myLooter ~= nil and entry.looter == myLooter)) then
                    local avail = ns.LootIdentity.LootedCount(entry) - (reserved[key] or 0)
                    if avail >= need then
                        local bestActive = bestKey and activeRun and activeRun.items and (activeRun.items[bestKey] or 0) > 0
                        local curActive = activeRun and activeRun.items and (activeRun.items[key] or 0) > 0
                        if not bestKey or (curActive and not bestActive) or (curActive == bestActive and key < bestKey) then
                            bestKey, bestEntry = key, entry
                        end
                    end
                end
            end
            if bestKey then
                chosen = {
                    id = compID,
                    key = bestKey,
                    qty = need,
                    origin = reconstructItemOrigin(s, bestKey, bestEntry, need),
                }
            end
        end

        if not chosen then return nil end
        reserved[chosen.key] = (reserved[chosen.key] or 0) + need
        matches[#matches + 1] = chosen
    end

    return matches
end

function Tracker.MatchCombineSessionInputs(recipe)
    local s = ns.db and ns.db.session
    if not s or (not s.running and not s.startedAt) then return nil end
    return matchCombineInputs(s, recipe, 1)
end

local function combineDestination(matches)
    local activeRun = ns.db and ns.db.run
    local activeSerial = activeRun and activeRun.lootSerial
    local activeZone = activeRun and activeRun.key and ("inst:" .. activeRun.key) or nil
    local pendingSerial = pendingMap and pendingMap.lootSerial
    local bestZone, bestRun = nil, nil
    for i = 1, #matches do
        local origin = matches[i].origin
        local oz = origin and origin.zone or nil
        local orun = origin and origin.run or nil
        if pendingSerial and orun == pendingSerial then
            return nil, pendingSerial
        end
        if activeSerial and orun == activeSerial and (not activeZone or oz == activeZone) then
            return oz or activeZone, orun
        end
        if orun and (not bestRun or orun > bestRun) then
            bestZone, bestRun = oz, orun
        elseif not bestZone and oz then
            bestZone, bestRun = oz, orun
        elseif bestZone and oz and not bestZone:match("^inst:") and oz:match("^inst:") and not bestRun then
            bestZone, bestRun = oz, orun
        end
    end
    return bestZone, bestRun
end

local function findFinishedRun(s, serial)
    if not s or not serial or not ns.db or type(ns.db.runHistory) ~= "table" then return nil end
    for i = 1, #ns.db.runHistory do
        local hist = ns.db.runHistory[i]
        if ns.RunReview.Owns(hist, serial)
            and (not s.startedAt or (hist.lootSessionStart or hist.sessionStart) == s.startedAt) then
            return hist
        end
    end
    return nil
end

local function amendFinishedRunDelta(hist, deltaCopper, deltaConfirmed)
    if not hist then return end
    if (hist.pendingCount or 0) == 0 then hist.countedCopper = hist.copper end
    hist.copper = math.max(0, (hist.copper or 0) + deltaCopper)
    hist.confirmed = math.max(0, math.min(hist.copper, (hist.confirmed or 0) + deltaConfirmed))
    commitRunValue(hist)
end

local function removeDeferredInput(hist, entry, qty)
    if not hist or type(hist.pendingItems) ~= "table" then return false end
    local rem = qty
    for i = #hist.pendingItems, 1, -1 do
        local p = hist.pendingItems[i]
        if p.id == entry.id and (not p.link or p.link == entry.link) then
            local take = math.min(rem, p.count or 0)
            p.count = (p.count or 0) - take
            hist.pendingCount = math.max(0, (hist.pendingCount or 0) - take)
            if p.count <= 0 then table.remove(hist.pendingItems, i) end
            rem = rem - take
            if rem <= 0 then break end
        end
    end
    if #hist.pendingItems == 0 then
        hist.pendingItems = nil
        commitRunValue(hist)
    end
    return rem < qty
end

local function applyCombine(s, link, id, qty, matches)
    local destZone, destRun = combineDestination(matches)
    local activeRun = ns.db and ns.db.run
    local activeSerial = activeRun and activeRun.lootSerial
    local finishedDest = (destRun and destRun ~= activeSerial) and findFinishedRun(s, destRun) or nil

    -- Capture each component's value before decrementing so finished runs in runHistory
    -- (and lifetime measuredCopper / RunReview) stay exact without cross-run double counting.
    local finishedDeductions = {}
    for i = 1, #matches do
        local m = matches[i]
        local entry = m.key and s.items[m.key]
        local orun = m.origin and m.origin.run
        if entry and orun and orun ~= activeSerial then
            local hist = findFinishedRun(s, orun)
            if hist then
                local total, fixed = 0, 0
                local frozen = hist.combineValues and hist.combineValues[m.key]
                if frozen and (frozen.count or 0) > 0 then
                    local take = math.min(m.qty, frozen.count)
                    total = math.floor((frozen.total * take) / frozen.count + 0.5)
                    fixed = math.floor((frozen.fixed * take) / frozen.count + 0.5)
                    frozen.total = math.max(0, frozen.total - total)
                    frozen.fixed = math.max(0, frozen.fixed - fixed)
                    frozen.count = frozen.count - take
                    if frozen.count <= 0 then hist.combineValues[m.key] = nil end
                    if not next(hist.combineValues) then hist.combineValues = nil end
                elseif not entry.pendingQualityCheck then
                    local f, e = splitValue(entry, m.qty)
                    total, fixed = f + e, f
                end
                finishedDeductions[#finishedDeductions + 1] = {
                    hist = hist, entry = entry, qty = m.qty,
                    pending = (not frozen) and entry.pendingQualityCheck == true,
                    total = total, fixed = fixed,
                }
            end
        end
    end

    for i = 1, #matches do
        local m = matches[i]
        Tracker.DecrementItem(m.key, m.qty, m.origin)
    end
    for i = 1, #finishedDeductions do
        local d = finishedDeductions[i]
        if d.pending then
            removeDeferredInput(d.hist, d.entry, d.qty)
        elseif d.total > 0 then
            amendFinishedRunDelta(d.hist, -d.total, -d.fixed)
        end
    end

    Tracker.AddLootedItem(link, id, qty, {
        session = s,
        zone = destZone,
        run = destRun,
        finished = finishedDest,
        combine = true,
    }, false)
    pendingCombine = nil
    recentCombine = { session = s, id = id, expires = monoNow() + 3 }
    ns.Emit("COMBINE_COMPLETED", id, COMBINE_RECIPES[id])
    return true
end

local function handleCombinedItem(s, link, id, qty)
    local recipe = COMBINE_RECIPES[id]
    if not recipe then return false end
    local now = monoNow()
    if recentCombine and recentCombine.session == s and recentCombine.id == id and now <= recentCombine.expires then
        recentCombine = nil
        return true
    end
    if not s or (not s.running and not s.startedAt) then return false end
    local snap = (pendingCombine and pendingCombine.session == s and pendingCombine.resultID == id
        and now <= pendingCombine.expires) and pendingCombine.matches or nil
    local matches = matchCombineInputs(s, recipe, qty, snap)
    if not matches then
        if pendingCombine and pendingCombine.resultID == id then pendingCombine = nil end
        return false
    end
    return applyCombine(s, link, id, qty, matches)
end

local function tryFinishPendingCombine()
    local cast = pendingCombine
    if not cast then return end
    local s = ensureSession()
    if cast.session ~= s or monoNow() > cast.expires then
        pendingCombine = nil
        return
    end
    if not cast.succeeded or not ns.PlainNum(cast.beforeResult) or type(cast.beforeInputs) ~= "table" then return end
    local recipe = COMBINE_RECIPES[cast.resultID]
    if not recipe then pendingCombine = nil; return end
    local resCount, resLink = scanInventoryItem(cast.resultID)
    if not resCount or not resLink or resCount <= cast.beforeResult then return end
    for i = 1, #recipe.inputs do
        local inp = recipe.inputs[i]
        local before = cast.beforeInputs[inp.id]
        local cur = scanInventoryItem(inp.id)
        if not ns.PlainNum(before) or not cur or cur > before - (inp.qty or 1) then return end
    end
    local matches = matchCombineInputs(s, recipe, 1, cast.matches)
    if not matches then
        pendingCombine = nil
        return
    end
    applyCombine(s, resLink, cast.resultID, 1, matches)
end

local function onCombineSpell(event, unit, castGUID, spellID)
    if not ns.PlainStr(unit) or unit ~= "player" or not ns.PlainNum(spellID) then return end
    local resultID = COMBINE_SPELLS[spellID]
    if not resultID then return end
    local guid = ns.PlainStr(castGUID) and castGUID ~= "" and castGUID or nil
    if event == "UNIT_SPELLCAST_SENT" or event == "UNIT_SPELLCAST_START" then
        if pendingCombine and guid and pendingCombine.guid == guid then return end
        local s = ensureSession()
        if not s or (not s.running and not s.startedAt) then return end
        local recipe = COMBINE_RECIPES[resultID]
        local matches = matchCombineInputs(s, recipe, 1)
        if not matches then return end
        local beforeResult = scanInventoryItem(resultID)
        local beforeInputs = {}
        for i = 1, #recipe.inputs do
            local compID = recipe.inputs[i].id
            beforeInputs[compID] = scanInventoryItem(compID)
        end
        pendingCombine = {
            session = s,
            resultID = resultID,
            spellID = spellID,
            guid = guid,
            matches = matches,
            beforeResult = beforeResult,
            beforeInputs = beforeInputs,
            expires = monoNow() + 15,
        }
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local cast = pendingCombine
        if not cast or cast.spellID ~= spellID or (cast.guid and guid and cast.guid ~= guid) then return end
        if cast.session ~= ensureSession() then pendingCombine = nil; return end
        cast.succeeded = true
        cast.expires = monoNow() + 4
        tryFinishPendingCombine()
    else
        local cast = pendingCombine
        if cast and not cast.succeeded and cast.spellID == spellID and (not cast.guid or not guid or cast.guid == guid) then
            pendingCombine = nil
        end
    end
end

local function lootSource(s, link, id, qty)
    local container = openLoot and liveContainer(s, ns.Now())
    local roll, token
    if next(rolls) and not ns.LootIdentity.Blocked(true) then
        local itemLoot = ns.Lockouts.IsItemLoot()
        roll, token = matchingRoll(s, Tracker.LootKey(link, id), qty, false, container or itemLoot)
        -- A fresh pull can drop the same thing as an outstanding roll.
        -- Before the next pull the chat line alone is still unambiguous.
        local run = ns.db.run
        if roll and not roll.won and (itemLoot == false or (run and run.hadActivity))
            and (not run or run.lootSerial ~= roll.run) then
            roll, token = nil, nil
        end
    end
    -- Purchases and buybacks are pushed loot and never reach this path.
    -- A spellbook cast can finish with the merchant already open.
    if not (roll and roll.won) and not ns.LootIdentity.Blocked(true)
        and ns.Disenchant.CaptureMaterial(s, link, id, qty) then return nil, true end
    if roll then rolls[token] = nil end
    return roll or container
end

function Tracker.OnChatLoot(msg)
    local link, id, qty, isPushed, isCreated = Tracker.ParseSelfLoot(msg)
    if not link or not qty or qty <= 0 then return end
    local s = ensureSession()
    if isCreated then
        if COMBINE_RECIPES[id] then
            handleCombinedItem(s, link, id, qty)
        end
        return
    end
    if isPushed and isNonFarmUIActive() then return end
    if isPushed and COMBINE_RECIPES[id] then
        handleCombinedItem(s, link, id, qty)
        return
    end
    settleAfk(s)
    local wantAlert = (ns.db and ns.db.hud and ns.db.hud.dropAlert == true) or false
    local canResume = (not s.running) and canAutoResumeOnLoot(s) or false
    if not s.running and not canResume and not wantAlert and not ns.db.run and not isInFarmInstance()
        and not Tracker.AwaitingLoot(s) then
        return
    end
    local followup, captured
    if not isPushed then
        followup, captured = lootSource(s, link, id, qty)
        if captured then return end
    end
    -- CHAT_MSG_LOOT can arrive before the idle flag event. Resume before
    -- recording the first pull, and keep the original roll/container attached.
    if canResume and not isPushed and not isNonFarmUIActive()
        and not (followup and isBetweenFarms(s)) then
        Tracker.StartSession()
    end
    if not isPushed and not followup then ns.Lockouts.OnActivity("loot") end
    if not s.running and pendingMap and pendingMap.auto and not isPushed and not followup and not ns.Lockouts.IsItemLoot() then
        local drops = pendingMap.drops or {}
        drops[#drops + 1] = { link = link, id = id, qty = qty }
        pendingMap.drops = drops
        return
    end
    if s.running or (followup and isBetweenFarms(s)) then
        Tracker.AddLootedItem(link, id, qty, followup, isPushed)
        return
    end
    -- Session is Ready/Paused: still show valuable-drop alert on genuine mob/chest/roll loot
    -- without starting the GPH session or mutating session loot/totals.
    if isPushed or isNonFarmUIActive() then return end
    if wantAlert then evaluateStandaloneDropAlert(link, id, qty) end
end

function Tracker.OnChatMoney(msg)
    local copper = Tracker.ParseLootMoney(msg)
    if copper <= 0 then return end
    local s = ensureSession()
    settleAfk(s)
    local container = openLoot and liveContainer(s, ns.Now())
    if container then
        if not s.running and not isBetweenFarms(s) then return end
    else
        if ns.Lockouts.IsItemLoot() and (not s.running or ns.LootIdentity.Blocked()) then return end
        if not s.running and canAutoResumeOnLoot(s) then Tracker.StartSession() end
        ns.Lockouts.OnActivity("loot")
        if not s.running then
            if pendingMap and pendingMap.auto then pendingMap.coins = (pendingMap.coins or 0) + copper end
            return
        end
    end
    clearAutoStart()
    local zk, run = lootDestination(s, container)
    if container then container.credited = true end
    s.rawCopper = s.rawCopper + copper
    if zk then s.zoneRaw[zk] = (s.zoneRaw[zk] or 0) + copper end
    if run then run.rawCopper = (run.rawCopper or 0) + copper end
    emitTrackerUpdated()
end

local function readRepairCost()
    if type(GetRepairAllCost) ~= "function" then return 0 end
    local ok, cost, canRepair = pcall(GetRepairAllCost)
    if ok and ns.PlainNum(cost) and cost >= 0 and ns.Plain(canRepair) and (canRepair or cost == 0) then
        return math.floor(cost + 0.5), true
    end
    return 0
end

-- Repair All already moved the quote to pending. A money or durability
-- notification can still report the original quote while the server catches up.
local function staleRepairQuote(cost, now)
    return lastRepairEstimate == 0 and cost > 0 and cost == repairAllQuote and now - pendingRepairAt <= 3
end

-- A balance taken after a debit can outlive the durability notification
-- which identifies that exact debit as a repair.
function Tracker.ReceiptAdjustments()
    return receiptRepairs, lastMerchantSpend
end

-- Keep the wallet comparable even while the clock is paused. Only charge
-- the session for repairs made while tracking or auto-paused in town.
local function recordVendorRepair(amount)
    receiptRepairs = receiptRepairs + amount
    if Tracker.CanProcessLoot() then Tracker.AddRepairCost(amount) end
end

local function noteRepairAll(useGuild, cost)
    if not Tracker.HasSessionContext() then return end
    if cost <= 0 then cost = lastRepairEstimate end
    if not useGuild then
        local ok, money = pcall(GetMoney)
        if cost <= 0 or not ok or not ns.PlainNum(money) then return end
        -- A post-hook can already see the debit rather than the old balance.
        if money < cost and not (lastMoney and lastMoney - money == cost) then return end
    end
    -- A guild repair can also leave the old quote visible for a frame.
    -- Remember that quote, but it never offsets a personal payment.
    pendingRepairAmount = useGuild and 0 or cost
    pendingRepairAt, repairAllQuote = monoNow(), cost
    lastRepairEstimate, lastMerchantSpend = 0, nil
end

local function onRepairAll(useGuild)
    if ns.IsSecret(useGuild) then return end
    if inMerchant then
        noteRepairAll(useGuild, readRepairCost())
    elseif type(CanMerchantRepair) == "function" then
        -- An auto-repair addon can receive MERCHANT_SHOW before our listener.
        local ok, repairs = pcall(CanMerchantRepair)
        if ok and ns.Plain(repairs) and repairs then
            earlyRepair = { at = monoNow(), guild = useGuild, cost = readRepairCost() }
        end
    end
end

-- A merchant may send one wallet update for selling loot and repairing gear.
-- Only a matching, observed repair can explain the shortfall on a proven sale.
function Tracker.ConfirmVendorRepair(amount, money, walletChanged, sameVisit)
    if amount <= 0 or not Tracker.HasSessionContext() then return false end
    local now = monoNow()
    local pending = pendingRepairAmount == amount and now - pendingRepairAt <= 3
    if inMerchant then
        if not sameVisit then return false end
        local cost, valid = readRepairCost()
        if not valid then return false end
        -- A quote alone can fall when damaged gear leaves a bag.
        local stale = staleRepairQuote(cost, now)
        if not (pending and (cost == lastRepairEstimate or (stale and walletChanged)))
            and not (walletChanged and lastRepairEstimate - cost == amount) then return false end
        if not stale then lastRepairEstimate = cost end
    elseif not pending or not repairGraceUntil or now > repairGraceUntil then
        -- After close only a repair witnessed while the merchant was open
        -- can complete an existing receipt. The quote is no longer reliable.
        return false
    end
    lastMoney, pendingRepairAmount, lastMerchantSpend, repairGraceUntil = money, 0, nil, nil
    recordVendorRepair(amount)
    return true
end

function Tracker.OnMoneyChanged()
    if type(GetMoney) ~= "function" then return end
    local ok, cur = pcall(GetMoney)
    if not ok or not ns.PlainNum(cur) then return end
    if lastMoney == nil then
        lastMoney = cur
        return
    end
    local delta = cur - lastMoney
    lastMoney = cur
    if delta < 0 and inMerchant then
        if not Tracker.HasSessionContext() then
            lastRepairEstimate = readRepairCost()
            pendingRepairAmount, lastMerchantSpend = 0, nil
        else
            local canRep = type(CanMerchantRepair) ~= "function" or CanMerchantRepair()
            if ns.Plain(canRep) and canRep then
                local newRep, valid = readRepairCost()
                if not valid then return end
                local paidRepair = lastRepairEstimate - newRep
                local now = monoNow()
                if paidRepair > 0 and paidRepair <= -delta then
                    recordVendorRepair(paidRepair)
                    lastRepairEstimate = newRep
                    pendingRepairAmount = 0
                    lastMerchantSpend = nil
                elseif pendingRepairAmount > 0 and (now - pendingRepairAt) <= 3 and -delta == pendingRepairAmount then
                    -- Covers both RepairAllItems with delayed GetRepairAllCost and single-item repairs
                    -- where UPDATE_INVENTORY_DURABILITY fired just before PLAYER_MONEY.
                    recordVendorRepair(pendingRepairAmount)
                    lastRepairEstimate = math.min(newRep, lastRepairEstimate)
                    pendingRepairAmount = 0
                    lastMerchantSpend = nil
                else
                    -- Remember unmatched merchant spend for <= 3s in case single-item repair fires
                    -- PLAYER_MONEY before UPDATE_INVENTORY_DURABILITY / GetRepairAllCost updates.
                    lastMerchantSpend = { amount = -delta, at = now }
                    if paidRepair > 0 then
                        pendingRepairAmount, pendingRepairAt = paidRepair, now
                    end
                    if not staleRepairQuote(newRep, now) then lastRepairEstimate = newRep end
                end
            end
        end
    end
end

function Tracker.AddRepairCost(copper)
    if not ns.PlainNum(copper) or copper <= 0 then return end
    clearAutoStart()
    local s = ensureSession()
    s.repairCopper = s.repairCopper + floor(copper + 0.5)
    emitTrackerUpdated()
end

function Tracker.OnItemDataLoaded(itemID, success)
    if not itemID then return end
    if success == false then
        -- A later successful result may still arrive via the other Forever item event.
        pendingStandaloneAlerts[itemID] = nil
        return
    end
    if not success then return end
    local waiting = pendingItemLoads[itemID]
    local standalone = pendingStandaloneAlerts[itemID]
    local darkProxyRefresh = false
    if itemID == ns.Prices.DARK_RUNE_ID and ns.db and ns.db.prices and ns.db.prices.demonicRuneAsDarkRune == true then
        local s = ns.db.session
        if type(s) == "table" and type(s.items) == "table" then
            for _, entry in pairs(s.items) do
                if entry.id == ns.Prices.DEMONIC_RUNE_ID and (entry.count or 0) > 0
                    and (not entry.source or entry.source == "VND")
                    and not entry.forcedVendor and not ns.Prices.GetEntryRule(entry) then
                    darkProxyRefresh = true
                    break
                end
            end
        end
    end
    if not waiting and not standalone and not darkProxyRefresh then return end
    -- TSM, aux and Auctioneer never report new prices. This is when a vendor price
    -- remembered from before they were ready gets replaced.
    ns.Prices.InvalidateCache()
    if darkProxyRefresh then
        pendingItemLoads[itemID] = nil
        Tracker.RevalueAllItems(false)
    elseif waiting then
        pendingItemLoads[itemID] = nil
        Tracker.RevalueAllItems(true, itemID)
    end
    if standalone then
        if (monoNow() - (standalone.at or 0)) > 60 then
            pendingStandaloneAlerts[itemID] = nil
            return
        end
        local unitVal, src, _, _, _, meta = ns.Prices.Evaluate(standalone.link, itemID, true)
        if meta then
            pendingStandaloneAlerts[itemID] = nil
            local isVndRule = ns.Prices.IsVendorValued(itemID, Tracker.ItemKey(standalone.link, itemID))
            local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
            if not isVndRule and meetsQualityFilter(itemID, meta.quality, minQ) then
                maybeEmitBigDrop(meta.name, meta.quality, meta.icon, standalone.qty, unitVal * standalone.qty, src)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Session timing & GPH (wait for a full minute before projecting a rate)
-- ---------------------------------------------------------------------------
local function elapsedTime(s, now)
    local t, resumed = now or ns.Now(), s.resumedAt
    local live = (s.running and type(resumed) == "number" and t >= resumed) and (t - resumed) or 0
    return max(0, (s.elapsed or 0) + live)
end

function Tracker.GetElapsed(now)
    return elapsedTime(ensureSession(), now)
end

local function sessionHasData(s, elapsed, gross)
    return (s.pendingCount or 0) > 0 or elapsed > 0 or gross > 0
        or (s.salesCopper or 0) > 0
        or (s.repairCopper or 0) > 0 or (s.consumableCopper or 0) > 0
end

-- Keep the HUD clock and the complete session view on the same numbers.
-- Reading just the rates does not build a stats table each second.
local function liveRates(s, now)
    local elapsed = elapsedTime(s, now)
    local gross = (s.rawCopper or 0) + (s.itemCopper or 0)
    local pcfg = ns.db.prices
    local repairs = (pcfg and pcfg.deductRepairs) and (s.repairCopper or 0) or 0
    local consumables = (pcfg and pcfg.deductConsumables) and (s.consumableCopper or 0) or 0
    local costs = repairs + consumables
    local net = gross - costs
    local gph, netGph = 0, 0
    if elapsed >= 60 then
        local denom = elapsed
        gph = floor(gross * 3600 / denom + 0.5)
        netGph = floor(net * 3600 / denom + 0.5)
    end
    return s.running and true or false, elapsed, gph, netGph, gross, net,
        sessionHasData(s, elapsed, gross), s.ahEstCopper or 0, s.autoPauseReason, costs
end

function Tracker.GetLiveRates(now)
    return liveRates(ensureSession(), now)
end

function Tracker.FillStats(dst, now)
    local s = ensureSession()
    local running, elapsed, gph, netGph, gross, net, hasData, ahEst, autoPause, costs = liveRates(s, now)
    local raw = s.rawCopper or 0
    local sales = s.salesCopper
    local valued = s.valuedSalesCopper or 0
    local item = s.itemCopper or 0
    local vendor = s.vendorCopper or 0
    dst.running = running
    dst.autoPauseReason = autoPause
    dst.hasData = hasData
    dst.elapsed = elapsed
    dst.freeBagSlots = freeBagSlots
    dst.rawCopper = raw
    dst.salesCopper = sales
    dst.receivedCopper = raw + sales
    dst.unvaluedSalesCopper = sales - valued
    dst.unsoldCopper = item - valued
    dst.itemCopper = item
    dst.vendorCopper = vendor
    dst.ahEstCopper = ahEst
    dst.demonicRuneCount = s.demonicRuneCount or 0
    dst.demonicRuneCopper = s.demonicRuneCopper or 0
    dst.pendingCount = s.pendingCount or 0
    dst.confirmed = raw + vendor
    dst.repairCopper = s.repairCopper or 0
    dst.consumableCopper = s.consumableCopper or 0
    dst.deductedCosts = costs
    dst.gross = gross
    dst.net = net
    dst.gph = gph
    dst.netGph = netGph
    dst.recent = s.recent
    dst.items = s.items
    dst.runsCompleted = s.runsCompleted or 0
    return dst
end

function Tracker.GetStats(now)
    return Tracker.FillStats({}, now)
end

function Tracker.GetSessionDotState()
    local s = ns.db and ns.db.session
    if type(s) ~= "table" then return "ready" end
    if s.running then return "running" end
    local gross = (s.rawCopper or 0) + (s.itemCopper or 0)
    if s.autoPauseReason ~= nil or sessionHasData(s, s.elapsed or 0, gross) then return "paused" end
    return "ready"
end

function Tracker.GetSortedItems()
    local s = ensureSession()
    if not perf.sortedDirty and perf.sortedSession == s then
        return perf.sorted
    end
    local out = perf.sorted
    local prevN = #out
    local n = 0
    for _, entry in pairs(s.items) do
        if entry.count > 0 then
            n = n + 1
            out[n] = entry
        end
    end
    for i = n + 1, prevN do out[i] = nil end
    if n > 1 then table.sort(out, sortItemsByValue) end
    perf.sortedSession = s
    perf.sortedDirty = false
    perf.latestDirty = true
    return out
end

-- The same rows with the newest drop on top.
function Tracker.GetLatestItems()
    local src = Tracker.GetSortedItems()
    local out = perf.latest
    if not perf.latestDirty and #out == #src then return out end
    for i = 1, math.max(#src, #out) do out[i] = src[i] end
    if #out > 1 then table.sort(out, sortItemsByLatest) end
    perf.latestDirty = false
    return out
end

-- ---------------------------------------------------------------------------
-- Instance Run Timer & Personal Best (PB) comparison per instance
-- ---------------------------------------------------------------------------
local function instanceKey(instID, name)
    if ns.PlainNum(instID) and instID > 0 then
        return tostring(instID)
    end
    return tostring(name or "instance")
end

function Tracker.MarkRunActivity()
    perf.doorResume = nil
    perf.autoStartAgain = nil -- a pull or a corpse proves we were let in
    if pendingMap then return end
    local r = ns.db and ns.db.run
    if r and not r.corpsePaused and not ns.Lockouts.IsItemLoot() then
        r.hadActivity = true
        -- Ready times the entire dungeon. A stopped clock during a pull
        -- cannot supply a full run time even if the player resumes later.
        if r.sessionPaused then r.missedActivity = true end
        if not (ns.db.session and ns.db.session.running) then r.measured = false end
    end
end

function Tracker.StartRun(instID, name, now, returning)
    if not ns.db then ns.InitDB() end
    perf.quietExit = nil
    local t = now or ns.Now()
    local s = ns.db.session
    local startPaused = (type(s) == "table" and not s.running and (s.startedAt ~= nil or s.autoPauseReason ~= nil))
    local owner, startChar = ns.CharKey()
    local cur = ns.Lockouts.GetCurrentInstance()
    ns.db.run = {
        visit = cur and cur.instanceID == instID and cur.visit or nil,
        key = instanceKey(instID, name),
        instanceID = instID or 0,
        name = name or "Instance",
        char = startChar,
        owner = owner,
        measured = s and s.running == true or false,
        elapsed = 0,
        resumedAt = (not startPaused) and t or nil,
        hadActivity = false,
        corpsePaused = false,
        sessionPaused = startPaused and true or false,
        rawCopper = 0,
        frozenItemCopper = 0,
        items = {},
    }
    if returning then
        ns.RunReview.Resume(ns.db.run)
        ns.db.run.returnedAt = ns.Now()
        settleVisit(ns.db.run)
        pbFlashUntil = 0
    end
    emitTrackerUpdated()
end

function Tracker.PauseRunForCorpse(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    local t = now or ns.Now()
    if ns.PlainNum(r.resumedAt) and t >= r.resumedAt then
        r.elapsed = (r.elapsed or 0) + (t - r.resumedAt)
    end
    r.resumedAt = nil
    r.corpsePaused = true
    emitTrackerUpdated()
end

function Tracker.ResumeRun(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    r.loggedOutAt = nil
    r.corpsePaused = false
    if not r.resumedAt and not r.sessionPaused then
        r.resumedAt = now or ns.Now()
    end
    emitTrackerUpdated()
end

local function recordRunTime(key, run, duration, t)
    if run.missedActivity or run.noRecord then return nil, nil, false end
    local rec = ns.db.bestRuns[key]
    if type(rec) ~= "table" then
        rec = { key = key }
        ns.db.bestRuns[key] = rec
    end
    rec.name = run.name or rec.name or "Instance"
    rec.lastSec = duration
    local best, prevBest, isNewPB = ns.Routes.Record(rec, run, duration, t)
    if run.continuation and not prevBest then isNewPB = false end
    if prevBest and isNewPB and not (run.continuation and not run.hadActivity) then
        pbFlashUntil = t + 12
        if ns.L and ns.L.MSG_NEW_PB then
            local diff = prevBest - duration
            local diffStr = ns.FormatDurationShort and ns.FormatDurationShort(diff) or ns.FormatDuration(diff)
            ns.Print(ns.L.MSG_NEW_PB:format(rec.name, ns.FormatDuration(duration), diffStr))
        end
    end
    return best, prevBest, isNewPB
end

function Tracker.FinishRun(now, forceIfActivity)
    if not ns.db or type(ns.db.run) ~= "table" then return false end
    local run = ns.db.run
    local t = now or ns.Now()
    local live = (ns.PlainNum(run.resumedAt) and t >= run.resumedAt) and (t - run.resumedAt) or 0
    local duration = math.floor((run.elapsed or 0) + live + 0.5)
    ns.db.run = nil

    local prev, index, slot = ns.RunReview.Previous(run)
    local partial = duration < MIN_PB_SECONDS and not forceIfActivity
    local extended = run.continuation and prev and not run.refused and duration > prev.duration
    if (not run.hadActivity and not extended) or (run.continuation and not prev) or (partial and not slot) then
        emitTrackerUpdated()
        return false
    end

    local s = ensureSession()
    local serial = run.lootSerial
    local quiet = extended and not run.hadActivity and run.returnedAt and t - run.returnedAt <= 10
        and ns.RunReview.QuietExit(run, prev)
    local missing = prev and prev.ledger == ns.db.sessionSerial and prev.missing
    if missing then run.missing = missing end
    local frozenCombineValues = nil
    if type(run.items) == "table" and s and type(s.items) == "table" then
        for key, count in pairs(run.items) do
            local entry = s.items[key]
            if entry and entry.missingPrice and not entry.pendingQualityCheck then
                local sale = run.sold and run.sold[key]
                ns.RunReview.RememberMissing(run, key, entry, count - (sale and sale.count or 0))
            end
            if entry and count > 0 and (COMBINE_INPUT_ITEMS[entry.id] or entry.looter) and not entry.pendingQualityCheck then
                local sale = run.sold and run.sold[key]
                local soldCount = (sale and sale.count) or 0
                local unsold = count - soldCount
                if unsold > 0 then
                    local fAll, eAll = splitValue(entry, count, soldCount, sale and sale.copper)
                    local soldPaid = math.min(count, soldCount) > 0 and ((sale and sale.copper) or 0) or 0
                    local totalUnsold = math.max(0, (fAll + eAll) - soldPaid)
                    local fixedUnsold = math.max(0, fAll - soldPaid)
                    frozenCombineValues = frozenCombineValues or {}
                    frozenCombineValues[key] = { count = unsold, total = totalUnsold, fixed = fixedUnsold }
                end
            end
        end
    end
    local runCopper, confirmed, pending = runTotals(run, s, true)
    local measured = run.measured == true and not run.missedActivity
    local serials
    if prev then
        if index then
            ns.RunReview.Withdraw(prev, index)
            ns.Routes.Withdraw(prev, run)
        else
            slot.partial = nil
        end
        runCopper, confirmed = runCopper + prev.copper, confirmed + prev.confirmed
        pending = pending + prev.pendingCount
        frozenCombineValues = ns.RunReview.MergeLoot(prev, run, frozenCombineValues)
        if prev.ledger == ns.db.sessionSerial then
            serials = prev.serials
            if prev.lootSerial and serial then
                serials = serials or {}
                serials[prev.lootSerial] = true
            end
            serial = serial or prev.lootSerial
        end
        if not prev.partial or prev.ledger ~= ns.db.sessionSerial then
            run.previousSession = prev.sessionStart or run.previousSession
        end
    end
    local counted = prev and prev.countedSession
    if not partial and not counted and measured and not run.previousSession and s.startedAt and t >= s.startedAt then
        s.runsCompleted = (s.runsCompleted or 0) + 1
        counted = true
    end

    local key = run.key or instanceKey(run.instanceID, run.name)
    local lt = ensureLifetime()
    local lzk = "inst:" .. key
    local pb, prevBest, isNewPB
    if not partial then
        if measured and not run.excludedFromStats then
            local lz = ensureZoneRec(lt, s, lzk)
            lz.name = run.name or lz.name
            lz.runs = (lz.runs or 0) + 1
            lz.runSec = (lz.runSec or 0) + duration
            if pending == 0 then addMeasuredRun(lz, duration, runCopper, confirmed, t, run.visit) end
        end
        pb, prevBest, isNewPB = recordRunTime(key, run, duration, t)
    end

    if type(ns.db.runHistory) ~= "table" then ns.db.runHistory = {} end
    local _, fallbackChar = ns.CharKey()
    local charName = (ns.PlainStr(run.char) and run.char ~= "") and run.char or fallbackChar
    local hist = {
        visit = run.visit, bosses = run.bosses, lastBoss = run.lastBoss, missedActivity = run.missedActivity,
        partial = partial or nil, countedSession = counted, ledger = ns.db.sessionSerial, serials = serials,
        key = key,
        instanceID = run.instanceID or 0,
        name = run.name or "Instance",
        duration = duration,
        copper = runCopper,
        confirmed = confirmed,
        measured = measured,
        pendingCount = pending,
        pendingItems = run.pendingItems,
        excludedFromStats = run.excludedFromStats,
        pb = pb,
        isNewPB = isNewPB,
        delta = prevBest and (duration - prevBest) or nil,
        at = t,
        char = charName,
        owner = run.owner,
        lootSerial = serial,
        sessionStart = run.previousSession or s.startedAt,
        -- New may be pressed mid-run. Only the new loot ledger owns this serial.
        lootSessionStart = run.previousSession and serial and s.startedAt or nil,
        combineValues = frozenCombineValues,
        missing = run.missing,
    }
    if serial or prev then
        for _, roll in pairs(rolls) do
            if roll.session == s and roll.expires >= t and (roll.run == serial or (prev and roll.finished == prev)) then
                roll.finished = hist
            end
        end
    end
    if quiet then
        quiet.hist, quiet.rev = hist, ns.Routes.rev
        perf.quietExit = quiet
    end
    if partial then
        slot.partial = hist
        emitTrackerUpdated()
        return false
    end
    table.insert(ns.db.runHistory, 1, hist)
    while #ns.db.runHistory > MAX_RUN_HISTORY do
        local evicted = table.remove(ns.db.runHistory)
        if quiet then quiet.evicted = evicted end
    end

    perf.bestDirty = true
    perf.histDirty = true
    ns.Emit("RUN_FINISHED", ns.db.runHistory[1])
    emitTrackerUpdated()
    return true
end

function Tracker.HasPBFlash(now)
    if pbFlashUntil == 0 then return false end
    if (now or ns.Now()) < pbFlashUntil then return true end
    pbFlashUntil = 0
    return false
end

function Tracker.GetLiveRunClock(now)
    local t = now or ns.Now()
    local pbFlash = pbFlashUntil > 0 and t < pbFlashUntil
    local run = ns.db and ns.db.run
    if type(run) ~= "table" then
        return false, 0, nil, nil, false, pbFlash, nil
    end
    local resumed = run.resumedAt
    local live = (type(resumed) == "number" and t >= resumed) and (t - resumed) or 0
    local elapsed = max(0, (run.elapsed or 0) + live)
    local rec = not run.missedActivity and ns.db.bestRuns and ns.Routes.LiveRow(ns.db.bestRuns[run.key], run)
    local pb = rec and rec.bestSec or nil
    local delta = pb and (elapsed - pb) or nil
    return true, elapsed, pb, delta, (resumed == nil), pbFlash, run.key
end

function Tracker.FillRunState(dst, now)
    local t = now or ns.Now()
    local run = ns.db and ns.db.run
    if type(run) ~= "table" then
        dst.active = false
        dst.pbFlash = t < pbFlashUntil
        dst.key, dst.paused, dst.sessionPaused, dst.name, dst.instanceID = nil, nil, nil, nil, nil
        dst.elapsed, dst.pb, dst.last, dst.avg, dst.count = nil, nil, nil, nil, nil
        dst.delta, dst.pace, dst.copper, dst.confirmed, dst.pendingCount, dst.measured = nil, nil, nil, nil, nil, nil
        return dst
    end
    local resumed = run.resumedAt
    local live = (type(resumed) == "number" and t >= resumed) and (t - resumed) or 0
    local elapsed = max(0, (run.elapsed or 0) + live)
    local saved = not run.missedActivity and ns.db.bestRuns and ns.db.bestRuns[run.key]
    local rec = saved and ns.Routes.LiveRow(saved, run)
    local pb = rec and rec.bestSec or nil
    local pace, delta = "first", nil
    if pb then
        delta = elapsed - pb
        pace = (elapsed <= pb) and "ahead" or "behind"
    end
    local copper, confirmed, pending = runTotals(run, ns.db.session)
    local prev = run.continuation and ns.RunReview.Previous(run)
    if prev then
        copper, confirmed, pending = copper + prev.copper, confirmed + prev.confirmed, pending + prev.pendingCount
    end
    dst.active = true
    dst.key = run.key
    dst.paused = (resumed == nil)
    dst.sessionPaused = run.sessionPaused and true or false
    dst.name = run.name
    dst.instanceID = run.instanceID
    dst.elapsed = elapsed
    dst.pb = pb
    dst.last = saved and saved.lastSec or nil
    dst.avg = (rec and rec.count and rec.count > 0) and floor(rec.totalSec / rec.count + 0.5) or nil
    dst.count = rec and rec.count or 0
    dst.delta = delta
    dst.pace = pace
    dst.copper = copper
    dst.confirmed = confirmed
    dst.pendingCount = pending
    dst.measured = run.measured == true
    dst.pbFlash = t < pbFlashUntil
    return dst
end

function Tracker.GetRunState(now)
    return Tracker.FillRunState({}, now)
end

function Tracker.GetBestRuns()
    if not ns.db or type(ns.db.bestRuns) ~= "table" then return {} end
    if not perf.bestDirty and perf.bestRef == ns.db.bestRuns then return perf.bestRuns end
    local out = {}
    ns.Routes.AddRows(out)
    if #out > 1 then table.sort(out, sortBestRuns) end
    perf.bestRuns = out
    perf.bestRef = ns.db.bestRuns
    perf.bestDirty = false
    return out
end

function Tracker.ClearBestRun(key, row)
    if ns.db and ns.db.bestRuns and key then
        ns.Routes.Clear(key, row)
        perf.bestDirty = true
        emitTrackerUpdated()
    end
end

local function setSkipped(hist, skip, snapshot)
    if not ns.Routes.SetSkipped(hist, skip, snapshot) then return end
    if skip then
        hist.kept = { pb = hist.pb, delta = hist.delta, isNewPB = hist.isNewPB }
        hist.pb, hist.delta, hist.isNewPB = nil, nil, false
        pbFlashUntil = 0
    elseif type(hist.kept) == "table" then
        hist.pb, hist.delta, hist.isNewPB = hist.kept.pb, hist.kept.delta, hist.kept.isNewPB
        hist.kept = nil
    end
end

-- Take a listed run out of the best times by hand, or put it back.
function Tracker.ToggleRunSkipped(hist)
    local status = ns.Routes.Status(hist)
    if not status then return false end
    local skip = status ~= "skip"
    local exit = perf.quietExit
    local pending = exit and exit.rev == ns.Routes.rev and ns.Now() - exit.door <= 10
    if pending and exit.routes and hist.key == exit.hist.key then
        -- Apply the click to both possible outcomes of this transfer.
        if hist == exit.hist then
            setSkipped(exit.prior, skip, exit.routes)
        else
            ns.Routes.SetSkipped(hist, skip, exit.routes)
        end
    end
    setSkipped(hist, skip)
    if pending then exit.rev = ns.Routes.rev end
    perf.bestDirty = true
    emitTrackerUpdated()
    return true
end

function Tracker.GetRunHistory()
    if not ns.db or type(ns.db.runHistory) ~= "table" then return {} end
    local src = ns.db.runHistory
    if not perf.histDirty and perf.histRef == src and perf.histLen == #src and perf.histHead == src[1] then
        return perf.runHist
    end
    local out, n = {}, 0
    for i = 1, #src do
        local rec = src[i]
        if type(rec) == "table" and ns.PlainNum(rec.duration) then
            n = n + 1
            out[n] = rec
        end
    end
    perf.runHist = out
    perf.histRef, perf.histLen, perf.histHead = src, #src, src[1]
    perf.histDirty = false
    return out
end

function Tracker.ClearRunHistory()
    if not ns.db then ns.InitDB() end
    ns.db.runHistory = {}
    for _, slot in ipairs(ns.db.lockouts) do slot.partial = nil end
    perf.histDirty = true
    emitTrackerUpdated()
end

-- ---------------------------------------------------------------------------
-- Voluntary 1-click chat / guild summary share (never auto-spams!)
-- ---------------------------------------------------------------------------
local function safeBoolCall(fn)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn)
    if not ok or not ns.Plain(v) then return false end
    return v == true or (type(v) == "number" and v ~= 0)
end

function Tracker.ShareChannelLabel(chan)
    local L = ns.L or {}
    if chan == "RAID" then return L.SHARE_CHAN_RAID or "Raid" end
    if chan == "PARTY" then return L.SHARE_CHAN_PARTY or "Party" end
    if chan == "GUILD" then return L.SHARE_CHAN_GUILD or "Guild" end
    if chan == "SAY" then return L.SHARE_CHAN_SAY or "Say" end
    return L.SHARE_CHAN_LOCAL or "Local chat"
end

function Tracker.CanShare()
    local s = ns.db and ns.db.session
    if type(s) == "table" then
        if (s.rawCopper or 0) > 0 or (s.itemCopper or 0) > 0
            or (s.repairCopper or 0) > 0 or (s.consumableCopper or 0) > 0
            or (s.pendingCount or 0) > 0 or (s.items and next(s.items) and ns.RunReview.OpenPrices(s, s) > 0) then
            return true
        end
    end
    local hist = ns.db and ns.db.runHistory
    if type(hist) == "table" and #hist > 0 then return true end
    local r = ns.db and ns.db.run
    return type(r) == "table" and (not r.corpsePaused) and true or false
end

function Tracker.ResolveShareChannel(channel)
    local req = ns.PlainStr(channel) and channel:lower():match("^%s*(.-)%s*$") or ""
    local inRaid = safeBoolCall(_G.IsInRaid)
    local inGroup = safeBoolCall(_G.IsInGroup)
    local inGuild = safeBoolCall(_G.IsInGuild)
    if req == "" or req == "auto" then
        -- Never auto-post to guild or /say on plain click; guild requires explicit Shift-click or /hf share guild.
        if inRaid then return "RAID", nil end
        if inGroup then return "PARTY", nil end
        return nil, nil
    end
    if req == "raid" or req == "r" then
        if inRaid then return "RAID", nil end
        return nil, "RAID"
    elseif req == "party" or req == "p" then
        if inGroup then return "PARTY", nil end
        return nil, "PARTY"
    elseif req == "guild" or req == "g" then
        if inGuild then return "GUILD", nil end
        return nil, "GUILD"
    elseif req == "say" or req == "s" then
        return "SAY", nil
    end
    return nil, "INVALID"
end

function Tracker.FormatShareText(kind, now, runEntry)
    local L = ns.L or {}
    local t = now or ns.Now()
    local lCount = 0
    if ns.Lockouts and ns.Lockouts.GetSlots then
        local _, cnt = ns.Lockouts.GetSlots(t)
        lCount = ns.PlainNum(cnt) and cnt or 0
    end
    local lockStr = (L.SHARE_LOCKOUTS_FMT or "%d/%d Lockouts"):format(lCount, ns.FOREVER_CAP or 5)

    if kind == "run" then
        local rec = (type(runEntry) == "table") and runEntry or nil
        if not rec then
            local hist = Tracker.GetRunHistory()
            if hist[1] and not (ns.db.run and ns.db.run.continuation) then
                rec = hist[1]
            else
                local rs = Tracker.GetRunState(t)
                if rs and rs.active then
                    rec = {
                        name = rs.name,
                        duration = rs.elapsed,
                        copper = rs.copper or 0,
                        confirmed = rs.confirmed,
                        pendingCount = rs.pendingCount,
                        pb = rs.pb,
                        isNewPB = false,
                        delta = rs.delta,
                    }
                end
            end
        end
        if not rec or not ns.PlainNum(rec.duration) then return nil end
        local durStr = ns.FormatDuration(rec.duration)
        local pbTag = ""
        if rec.isNewPB then
            if ns.PlainNum(rec.delta) and rec.delta < 0 then
                pbTag = (" (%s %s)"):format(L.SHARE_PB_TAG or "PB", ns.FormatDelta(rec.delta))
            else
                pbTag = (" (%s)"):format(L.SHARE_PB_TAG or "PB")
            end
        elseif ns.PlainNum(rec.delta) and rec.delta ~= 0 then
            pbTag = (" (%s)"):format(ns.FormatDelta(rec.delta))
        elseif rec.isNewPB == nil and ns.PlainNum(rec.pb) and rec.duration == rec.pb then
            pbTag = (" (%s)"):format(L.SHARE_PB_TAG or "PB")
        end
        local parts = { ("%s: %s%s"):format(rec.name or "Instance", durStr, pbTag) }
        if ns.PlainNum(rec.copper) and rec.copper > 0 then
            local estimate = rec.confirmed and rec.copper > rec.confirmed
            parts[#parts + 1] = ns.FormatGold(rec.copper, true) .. (estimate and "*" or "") .. " " .. L.RUN_BEFORE_COSTS
        end
        if (rec.pendingCount or 0) > 0 then parts[#parts + 1] = L.PRICE_OPEN end
        parts[#parts + 1] = lockStr
        return table.concat(parts, " · ")
    end

    local row, total, rate, pending, costs, tail
    if kind == "log" then
        row = ns.RunReview.SessionRow(runEntry)
        total, rate, pending = row.total, row.gph, runEntry.pending
        costs, tail = runEntry.copper - total, row.name
    else
        local session = ns.db.session
        row = Tracker.FillStats(perf.statsScratch, t)
        pending = ns.RunReview.OpenPrices(session, row)
        if row.gross <= 0 and row.repairCopper <= 0 and row.consumableCopper <= 0 and pending == 0 then return nil end
        local spot = ns.RunReview.Spots(session, t)[1]
        total, rate, costs = row.net, row.netGph, row.deductedCosts
        tail = (spot and spot.name .. " · " or "") .. lockStr
    end
    local mark = row.ahEstCopper > 0 and "*" or ""
    local prefix = row.elapsed >= 60 and (ns.FormatGPH(rate) .. L.GPH_SUFFIX .. mark .. " · ") or ""
    local value = (costs > 0 and L.NET_VALUE .. " " or "") .. ns.FormatGold(total, true) .. mark
    local open = (pending or 0) > 0 and (" · " .. L.PRICE_OPEN) or ""
    return ("HIVE Farm: %s%s (%s)%s · %s"):format(prefix, value,
        ns.FormatDuration(row.elapsed, row.elapsed >= 3600), open, tail)
end

function Tracker.ShareSummary(channel, kind, runEntry)
    local L = ns.L or {}
    local text = Tracker.FormatShareText(kind, nil, runEntry)
    if not text then
        ns.Print(L.MSG_SHARE_EMPTY or "Nothing to share yet — start a session or finish a run first.")
        return false, nil, nil
    end
    local chan, unavail = Tracker.ResolveShareChannel(channel)
    if chan then
        local nowMono = monoNow()
        if (nowMono - lastShareSentAt) < SHARE_COOLDOWN_SEC then
            ns.Print(L.MSG_SHARE_COOLDOWN or "Hold on a second before sharing again.")
            return false, "COOLDOWN", nil
        end
        local chatLocked = C_ChatInfo and type(C_ChatInfo.InChatMessagingLockdown) == "function"
            and safeBoolCall(C_ChatInfo.InChatMessagingLockdown)
        if chatLocked then
            ns.Print(text)
            ns.Print(L.MSG_SHARE_LOCKED or "Chat is currently restricted — shown only to you.")
            return false, "LOCKDOWN", text
        end
        local sendFn = (C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" and C_ChatInfo.SendChatMessage)
            or _G.SendChatMessage
        if type(sendFn) == "function" then
            local ok = pcall(sendFn, text, chan)
            if ok then
                lastShareSentAt = nowMono
                return true, chan, text
            end
        end
    end
    ns.Print(text)
    if unavail == "INVALID" then
        ns.Print(L.MSG_SHARE_INVALID or "Use party, raid, guild or say — shown only to you.")
    elseif unavail then
        ns.Print((L.MSG_SHARE_NO_CHAN or "Channel (%s) isn't active right now — shown only to you."):format(Tracker.ShareChannelLabel(unavail)))
    elseif not channel or channel == "" or (ns.PlainStr(channel) and channel:lower():match("^%s*(.-)%s*$") == "auto") then
        -- The command shares the current session, so it is no advice for an earlier run or session.
        ns.Print(runEntry and L.MSG_SHARE_LOCAL_PAST or L.MSG_SHARE_LOCAL)
    end
    return false, "LOCAL", text
end

-- ---------------------------------------------------------------------------
-- Silent logout/login persistence & WoW event wiring
-- ---------------------------------------------------------------------------
function Tracker.OnLogout()
    clearAutoStart()
    local now = ns.Now()
    local s = ensureSession()
    flushActiveZoneTime(s, now)
    if s.running and ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
        s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
    end
    s.resumedAt = nil

    if ns.db and type(ns.db.run) == "table" then
        local r = ns.db.run
        if ns.PlainNum(r.resumedAt) and now >= r.resumedAt then
            r.elapsed = (r.elapsed or 0) + (now - r.resumedAt)
        end
        r.resumedAt = nil
        r.loggedOutAt = now
    end
end

-- Active timers belong to a character on one realm. Keep db.run as the current
-- view for HUD consumers and park other characters without duplicating saved data.
local function restoreCharacterRun(s)
    local db = ns.db
    local owner, name = ns.CharKey()
    local r = db.run
    if r and not r.owner then
        -- 0.9.7 recorded only the name. Prefer the corresponding instance record.
        local prefix = (r.char or name) .. "-"
        for key, cur in pairs(db.activeInstances) do
            local named = key == owner and ns.legacyCharacter or key
            if named:sub(1, #prefix) == prefix and cur.instanceID == r.instanceID
                and cur.inside and cur.loggedOutAt == r.loggedOutAt then
                r.owner = key
                break
            end
        end
        local named = ns.legacyCharacter or owner
        r.owner = r.owner or ((not r.char or r.char == name) and owner or (prefix .. named:sub(#name + 2)))
    end
    if r and r.owner ~= owner then
        -- The session stays shared across characters. Keep its references live
        -- until New commits that session, including for parked characters.
        r.liveItems, r.resumedAt = nil, nil
        db.parkedRuns = db.parkedRuns or {}
        db.parkedRuns[r.owner] = r
        db.run = nil
    end
    if not db.run and db.parkedRuns then
        db.run = db.parkedRuns[owner]
        db.parkedRuns[owner] = nil
    end
    if db.run then
        if db.run.resumedAt ~= nil and not ns.PlainNum(db.run.resumedAt) then db.run.resumedAt = nil end
        db.run.sessionPaused = not s.running and (s.startedAt ~= nil or s.autoPauseReason ~= nil)
    end
end

function Tracker.OnLogin()
    local now = ns.Now()
    local s = ensureSession()
    combineRows = {}
    perf.sortedDirty, perf.bestDirty, perf.histDirty = true, true, true
    clearAutoStart()
    restoreCharacterRun(s)
    -- Older sessions recorded the selected source but not separate evidence
    -- for a disenchant quote. Preserve it before a new price scan can run.
    local retryPrices = false
    for _, entry in pairs(s.items) do
        countCombineRow(entry.id, 1)
        checkRuleVariant(entry, entry.link)
        if entry.pendingRevalue then retryPrices = true end
        if entry.pendingQualityCheck then entry.name = linkName(entry.link) or entry.name end
        local materials = ns.PlainStr(entry.source) and entry.source:sub(-3) == "-DE"
        if materials then
            entry.hadDE = true
        elseif entry.stale or (entry.source and entry.source ~= "VND") then
            entry.hadQuote = true
        end
        -- 0.9.7 had no receipt ledger. An unknown owner must not borrow
        -- the bank alt's profession during the first auction scan.
        if entry.canDisenchant == nil and (entry.pendingQualityCheck or entry.quality == 2 or entry.quality == 3) then
            entry.canDisenchant = materials
        end
    end
    upgradeLegacyGear(s)
    restoreLooters(s)
    for owner, index in pairs(s.looters) do
        if owner == ns.CharKey() or not (s.looterNames and s.looterNames[index]) then
            rememberLooterName(s, owner, index)
        end
    end
    -- Rebuild event subscriptions for unresolved items, without re-pricing
    -- already valued drops using a bank alt's profession or price sources.
    recomputeItemTotal(s)
    if s.pendingCount > 0 or retryPrices then
        for _, entry in pairs(s.items) do entry.pendingDropAlertQty = nil end
        Tracker.RevalueAllItems(true)
    else
        resolveSnapshots()
    end
    -- Silent persistence: ONLY resume if a session was actively running before logout!
    s.activeZoneSince = nil
    if s.running then
        s.resumedAt = now
        switchActiveZone(s, now)
    else
        s.resumedAt = nil
        s.activeZoneKey = nil
        s.activeZoneSince = nil
    end

    lastMoney = nil
    Tracker.SnapshotConsumables()

    emitTrackerUpdated()
end

-- A blank realm is not enough to transfer a character's bags. A matching
-- instance at login can still identify its saved timer and original visit.
local function resumeLegacyVisit(id)
    local legacy, owner, db = ns.legacyCharacter, ns.CharKey(), ns.db
    local cur = legacy and db.activeInstances[legacy]
    if not cur or not cur.inside or db.activeInstances[owner] or not cur.loggedOutAt or db.run then return end
    if id ~= cur.instanceID then return end
    local parked = db.parkedRuns and db.parkedRuns[legacy]
    if parked and (parked.instanceID ~= id or parked.loggedOutAt ~= cur.loggedOutAt) then return end
    db.activeInstances[owner], db.activeInstances[legacy] = cur, nil
    for _, row in ipairs(db.lockouts) do
        if row.owner == legacy and row.instanceID == id and row.time == cur.enteredAt then row.owner = owner end
    end
    if parked then
        db.parkedRuns[legacy], db.run = nil, parked
        parked.owner = owner
        local s = db.session
        parked.sessionPaused = not s.running and (s.startedAt ~= nil or s.autoPauseReason ~= nil)
    end
end

-- PLAYER_LOGIN can still report the loading screen as outside the dungeon.
-- Resume or finish a saved run only when the character enters the world.
local firstWorld = true
function Tracker.ReconcileLoginRun(now, checkExit)
    -- Some portals report "party" before the map has loaded. Keep the
    -- saved timer intact until our normal zone checks can identify it.
    Tracker.waitingForMap = true
    local isFarmInst = isInFarmInstance()
    if isFarmInst == nil then return end
    -- Reloads and reconnects can briefly report the player outside.
    -- Confirm the exit on the next map check before closing a saved visit.
    if checkExit and not isFarmInst then return end
    local instID
    if isFarmInst then
        local got, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if not got or not ns.PlainNum(id) or id <= 0 then return end
        instID = id
        resumeLegacyVisit(instID)
    end
    Tracker.waitingForMap = nil

    if type(ns.db.run) == "table" then
        local r = ns.db.run
        if not isFarmInst then
            if r.corpsePaused and isPlayerDeadOrGhost() then
                r.loggedOutAt = nil
            else
                Tracker.FinishRun(r.loggedOutAt or now)
            end
        else
            local visit = ns.db.activeInstances[ns.CharKey()]
            local resetOnAlt = visit and visit.instanceID == r.instanceID and visit.resetOffline
            if instID ~= r.instanceID or resetOnAlt then
                -- The zone check decides whether the destination is a
                -- fresh copy or a return to a different, still-open run.
                Tracker.FinishRun(r.loggedOutAt or now)
            else
                if not r.sessionPaused and not r.corpsePaused then
                    r.resumedAt = now
                else
                    r.resumedAt = nil
                end
                r.loggedOutAt = nil
            end
        end
    end

    emitTrackerUpdated()
end

-- Optional: a session that has not begun yet starts at the dungeon's door. One paused by hand
-- stays paused, and one paused for rest or AFK resumes by itself anyway.
local function autoStart(instID, enteredAt, awaitActivity, again)
    if awaitActivity then return end
    local s = ensureSession()
    if ns.db.hud.autoStart ~= true or s.running or s.startedAt or s.autoPauseReason ~= nil then return end
    if pendingMap and pendingMap.auto then pendingMap.started = true end
    Tracker.StartSession()
    if instID then
        perf.autoStartSession = s
        perf.autoStartInstID = instID
        perf.autoStartAt = enteredAt
        perf.autoStartAgain = again
    end
end

function Tracker.OnInstanceConfirmed(_, _)
    autoStart(nil, nil, false)
end

function Tracker.OnEntryDenied(instID, enteredAt, now)
    local s = ensureSession()
    local changed = false
    local returning = ns.db.run
    local recent = perf.quietExit
    perf.quietExit = nil
    if not returning and recent and now - recent.door <= 10 then
        if perf.doorResume and not s.running and s.autoPauseReason then
            local key = "inst:" .. recent.hist.key
            s.elapsed = max(0, s.elapsed - (recent.hist.at - perf.doorResume))
            s.zoneElapsed[key] = max(0, (s.zoneElapsed[key] or 0) - (recent.hist.at - recent.door))
        end
        ns.RunReview.RestoreTime(recent, s)
        perf.doorResume, perf.bestDirty, perf.histDirty = nil, true, true
        emitTrackerUpdated()
    elseif returning and returning.continuation and not returning.hadActivity then
        returning.refused = true
        -- Only roll back a clock resumed automatically at this door.
        -- A manual start outside or a continuously running farm stays intact.
        local resumed = perf.doorResume
        if resumed and s.running and s.resumedAt == resumed then
            perf.doorResume = nil
            local key = "inst:" .. returning.key
            if s.activeZoneKey == key and s.activeZoneSince then
                local flushed = max(0, s.activeZoneSince - max(resumed, returning.returnedAt or resumed))
                s.zoneElapsed[key] = max(0, (s.zoneElapsed[key] or 0) - flushed)
                s.activeZoneSince = now
            end
            s.resumedAt, returning.resumedAt = now, nil
            Tracker.PauseSession("outside")
        end
    end
    -- Without an instance the refusal hit a copy we had visited before. Its slot and timer
    -- stay, only a session that has just started at that door goes back.
    local again = instID == nil
    if again and not (perf.autoStartAgain and now - perf.autoStartAt <= 10) then return end
    if perf.autoStartSession == s
        and (instID == nil or perf.autoStartInstID == instID)
        and (enteredAt == nil or perf.autoStartAt == enteredAt)
        and (s.running or s.autoPauseReason ~= nil)
        and (s.rawCopper or 0) == 0 and (s.itemCopper or 0) == 0
        and (s.salesCopper or 0) == 0 and (s.pendingCount or 0) == 0
        and (s.repairCopper or 0) == 0 and (s.consumableCopper or 0) == 0
        and (s.runsCompleted or 0) == 0 and not next(s.items) then
        clearAutoStart()
        local t = now or ns.Now()
        ns.db.session = newSession(false, t)
        validatedSession = ns.db.session
        consumableSnap = nil
        perf.sortedDirty = true
        if ns.LootIdentity then ns.LootIdentity.Start(ns.db.session) end
        changed = true
    end
    local r = ns.db and ns.db.run
    if not again and type(r) == "table" and not r.hadActivity and r.instanceID == instID then
        ns.db.run = nil
        changed = true
    end
    if changed then
        emitTrackerUpdated()
    end
end

ns.On("INSTANCE_ENTERED", function(instID, name, now, awaitActivity)
    switchActiveZone(ensureSession(), now, "inst:" .. instanceKey(instID, name), name or "Instance", true)
    Tracker.CheckIdleAutoPause(true, now)
    local r = ns.db and ns.db.run
    if type(r) == "table" and r.instanceID == instID and not r.corpsePaused and (r.resumedAt or r.sessionPaused) then
        return
    end
    if type(r) == "table" then
        Tracker.FinishRun(now)
    end
    autoStart(instID, now, awaitActivity)
    Tracker.StartRun(instID, name, now)
end)

ns.On("INSTANCE_REENTERED", function(instID, name, now, previouslyActive)
    switchActiveZone(ensureSession(), now, "inst:" .. instanceKey(instID, name), name or "Instance", true)
    Tracker.CheckIdleAutoPause(true, now)
    local r = ns.db and ns.db.run
    if type(r) == "table" and r.instanceID == instID then
        autoStart(instID, now, false, true)
        Tracker.ResumeRun(now)
    else
        if r then Tracker.FinishRun(now) end
        autoStart(instID, now, false, true)
        Tracker.StartRun(instID, name, now, previouslyActive)
    end
end)

ns.On("INSTANCE_EXITED", function(_, _, _, now, isDeadOrGhost)
    switchActiveZone(ensureSession(), now)
    if isDeadOrGhost then
        Tracker.PauseRunForCorpse(now)
    else
        Tracker.FinishRun(now)
        Tracker.CheckIdleAutoPause(false, now)
    end
end)

ns.On("INSTANCES_RESET", function(now)
    if ns.db and type(ns.db.run) == "table" then
        Tracker.FinishRun(now)
    end
end)

ns.On("PRICES_UPDATED", function()
    Tracker.RevalueAllItems()
end)

ns.On("TRACKER_UPDATED", function()
    if not perf.internalEmit then
        perf.sortedDirty = true
        perf.bestDirty = true
        perf.histDirty = true
    end
end)

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        if type(GetMoney) == "function" then
            local ok, m = pcall(GetMoney)
            if ok and ns.PlainNum(m) then lastMoney = m end
        end
        local now = ns.Now()
        if firstWorld then
            firstWorld = false
            local visit = ns.Lockouts.GetCurrentInstance()
            Tracker.ReconcileLoginRun(now, visit and not visit.resetOffline and not visit.refused)
        end
        switchActiveZone(ensureSession(), now)
        finishStaleRunOutside(now, true)
        Tracker.RefreshBagSpace()
        Tracker.SnapshotConsumables()
        Tracker.CheckIdleAutoPause()
        -- After teleports (e.g. Hearthstone/Portal to Orgrimmar), IsResting() can flip slightly
        -- after PLAYER_ENTERING_WORLD; schedule a single follow-up check only when auto-pause is on.
        local curSess = ensureSession()
        if (curSess.running or curSess.autoPauseReason ~= nil)
            and ns.db and ns.db.hud and ns.db.hud.autoPauseIdle
            and C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(1.0, function()
                if ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                    ns.Tracker.CheckIdleAutoPause()
                end
            end)
        end
        emitTrackerUpdated()
    end)
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        switchActiveZone(ensureSession(), ns.Now())
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("ZONE_CHANGED", function()
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("ZONE_CHANGED_INDOORS", function()
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("CHAT_MSG_LOOT", function(_, msg) Tracker.OnChatLoot(msg) end)
    ns.RegisterEvent("LOOT_OPENED", closeContainer)
    ns.RegisterEvent("LOOT_CLOSED", closeContainer)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", function()
        closeContainer()
        pendingMap = nil
        pendingCombine = nil
        inMerchant, inTrade, inMail, inBank, inAuction = false, false, false, false, false
        pendingRepairAmount, repairGraceUntil, lastMerchantSpend, repairAllQuote = 0, nil, nil, 0
        earlyRepair = nil
    end)
    ns.RegisterEvent("UNIT_SPELLCAST_SENT", function(event, unit, _, castGUID, spellID)
        onCombineSpell(event, unit, castGUID, spellID)
    end)
    ns.RegisterEvent("UNIT_SPELLCAST_START", onCombineSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", onCombineSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_FAILED", onCombineSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_FAILED_QUIET", onCombineSpell)
    ns.RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", onCombineSpell)
    ns.RegisterEvent("START_LOOT_ROLL", watchRoll)
    ns.RegisterEvent("LOOT_ITEM_ROLL_WON", rollWon)
    ns.RegisterEvent("LOOT_ROLLS_COMPLETE", rollsComplete)
    ns.RegisterEvent("CANCEL_LOOT_ROLL", function(_, id) if ns.PlainNum(id) then rolls[id] = nil end end)
    ns.RegisterEvent("CANCEL_ALL_LOOT_ROLLS", function() rolls = {} end)
    ns.RegisterEvent("CHAT_MSG_MONEY", function(_, msg) Tracker.OnChatMoney(msg) end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        tryFinishPendingCombine()
        if Tracker.RefreshBagSpace() then
            emitTrackerUpdated()
        end
    end)
    ns.RegisterEvent("PLAYER_FLAGS_CHANGED", function(_, unit)
        if unit ~= nil and (not ns.PlainStr(unit) or unit ~= "player") then return end
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("PLAYER_UPDATE_RESTING", function()
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("PLAYER_MONEY", function() Tracker.OnMoneyChanged() end)
    ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", function(_, id, ok) Tracker.OnItemDataLoaded(id, ok) end)
    ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, id, ok) Tracker.OnItemDataLoaded(id, ok) end)
    ns.RegisterEvent("PLAYER_LOGOUT", function() Tracker.OnLogout() end)
    ns.RegisterEvent("MERCHANT_SHOW", function()
        inMerchant, repairGraceUntil = true, nil
        lastRepairEstimate = readRepairCost()
        pendingRepairAmount, repairAllQuote, lastMerchantSpend = 0, 0, nil
        if earlyRepair and earlyRepair.at == monoNow() then
            noteRepairAll(earlyRepair.guild, earlyRepair.cost)
        end
        earlyRepair = nil
        Tracker.SnapshotConsumables()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        local now = monoNow()
        if inMerchant and pendingRepairAmount > 0 then
            repairGraceUntil = now + ns.VendorReceipts.WINDOW
        end
        inMerchant, lastRepairEstimate, lastMerchantSpend, earlyRepair = false, 0, nil, nil
        blockPushedUntil = now + 1.5
        Tracker.SnapshotConsumables()
    end)
    ns.RegisterEvent("UPDATE_INVENTORY_DURABILITY", function()
        if not inMerchant then return end
        local newRep, valid = readRepairCost()
        if not valid then return end
        local now = monoNow()
        if newRep < lastRepairEstimate then
            local drop = lastRepairEstimate - newRep
            lastRepairEstimate = newRep
            if not Tracker.HasSessionContext() then
                pendingRepairAmount, lastMerchantSpend = 0, nil
            elseif lastMerchantSpend and now - lastMerchantSpend.at <= 3 and drop == lastMerchantSpend.amount then
                lastMerchantSpend.repaired = true
                lastMerchantSpend = nil
                recordVendorRepair(drop)
            else
                pendingRepairAmount = pendingRepairAmount + drop
                pendingRepairAt = now
            end
        elseif newRep > lastRepairEstimate and not staleRepairQuote(newRep, now) then
            lastRepairEstimate = newRep
        end
    end)
    ns.RegisterEvent("TRADE_SHOW", function() inTrade = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("TRADE_CLOSED", function() inTrade = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("MAIL_SHOW", function() inMail = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("MAIL_CLOSED", function() inMail = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("BANKFRAME_OPENED", function() inBank = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("BANKFRAME_CLOSED", function() inBank = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("AUCTION_HOUSE_SHOW", function() inAuction = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function() inAuction = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)

    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, "RepairAllItems", onRepairAll)
    end

    Tracker.OnLogin()
end)

ns.On("LOGIN", function()
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        if checkConsumablesDiff() then
            emitTrackerUpdated()
        end
    end)
end)
