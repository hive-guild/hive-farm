-- Parse only the player’s loot and coin messages.
local _, ns = ...
local Tracker, strbyte = ns.Tracker, string.byte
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
