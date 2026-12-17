-- Loot valuation is shared across characters. Permission to act on an item is not.
-- Only a newly observed GUID paired with a matching loot receipt grants permission.
local _, ns = ...
local ID = {}
ns.LootIdentity = ID
-- Includes the separate reagent bag in Forever. Free general bag slots are
-- still counted separately by Tracker, since gear cannot go in that bag.
ID.LastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS

local session, approved, ready, equipmentReady
local location
local known, fresh, receipts, bags = {}, {}, {}, {}
local contexts = {}
local MATCH_SECONDS = 2

local function readGUID(bag, slot)
    -- C_Item reads the location synchronously. Reuse it across a bag scan.
    if not location then location = ItemLocation:CreateEmpty() end
    if bag ~= nil then
        location:SetBagAndSlot(bag, slot)
    else
        location:SetEquipmentSlot(slot)
        local exists = C_Item.DoesItemExist(location)
        if ns.IsSecret(exists) then return end
        if not exists then return false end
    end
    local guid = C_Item.GetItemGUID(location)
    if ns.PlainStr(guid) and guid ~= "" then return guid end
end

function ID.GUID(bag, slot)
    local ok, guid = pcall(readGUID, bag, slot)
    if ok then return guid end
end

function ID.Readable(info)
    return type(info) == "table" and not ns.IsSecret(info) and ns.PlainNum(info.itemID)
        and ns.PlainNum(info.stackCount) and info.stackCount > 0
        and not ns.IsSecret(info.isLocked) and not ns.IsSecret(info.isBound)
        and not ns.IsSecret(info.hasLoot) and not ns.IsSecret(info.hasNoValue)
        and not ns.IsSecret(info.hyperlink)
end

function ID.QuestProtected(bag, slot)
    local ok, q = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
    if not ok or ns.IsSecret(q) or type(q) ~= "table" or ns.IsSecret(q.isQuestItem)
        or ns.IsSecret(q.questID) or ns.IsSecret(q.isActive) then return true end
    return q.isQuestItem ~= false or q.isActive or (q.questID or 0) > 0
end

function ID.Blocked(selling)
    for context in pairs(contexts) do
        if not selling or context ~= "MERCHANT_SHOW" then return true end
    end
    return false
end

function ID.CursorBusy()
    local cursor = CursorHasItem and CursorHasItem()
    local spell = SpellIsTargeting and SpellIsTargeting()
    return ns.IsSecret(cursor) or ns.IsSecret(spell) or cursor or spell
end

-- Never infer identity from a slot, link, name, or a previously accumulated loot count.
function ID.Record(guid, key, count)
    local record = equipmentReady and ready and session == ns.db.session and approved and approved[guid]
    if type(record) == "table" and record.key == key and record.count == count and session.items[key] then
        -- Pricing can change while the slot is locked or before the bag event.
        -- Only inherit evidence to withhold an action, never to authorize one.
        local entry = session.items[key]
        if entry.hadQuote then record.hadQuote = true end
        if entry.hadDE then record.hadDE = true end
        return record
    end
end

function ID.Owns(guid, key, count)
    return ID.Record(guid, key, count) ~= nil
end

-- Capture before consumption. The bag event can remove the GUID before the
-- success event arrives. The record carries only facts about this one drop.
function ID.Origin(item)
    if ID.Owns(item.guid, item.key, item.stackCount) then return approved[item.guid] end
end

function ID.Trim(s, zone)
    for _, records in pairs(s.lootGuids or {}) do
        for _, record in pairs(records) do
            if not zone or record.zone == zone then record.trimmed = true end
        end
    end
    for _, record in pairs(receipts) do
        if not zone or record.zone == zone then record.trimmed = true end
    end
end

local function sameStack(guid, count)
    local loc = C_Item.GetItemLocation(guid)
    if not ns.Plain(loc) then return false end
    local n = C_Item.GetStackCount(loc)
    return ns.PlainNum(n) and n == count
end

function ID.SameStack(guid, count)
    local ok, match = pcall(sameStack, guid, count)
    return ok and match
end

function ID.EquipmentReady()
    return equipmentReady
end

-- Removing a row revokes permission for every copy of that item in this session.
-- Otherwise looting an identical replacement would reactivate the removed GUID.
function ID.Revoke(s, key)
    for _, records in pairs(s.lootGuids or {}) do
        for guid, record in pairs(records) do
            if record.key == key then records[guid] = nil end
        end
    end
    if s ~= session then return end
    receipts[key] = nil
    for guid, record in pairs(fresh) do
        if record.key == key then fresh[guid] = nil end
    end
end

function ID.Live(item)
    if not item or not item.guid then return end
    local ok, info = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
    if not ok or not ID.Readable(info) or info.isLocked or info.itemID ~= item.id
        or not ns.PlainNum(info.stackCount) or info.stackCount ~= item.stackCount
        or ID.GUID(item.bag, item.slot) ~= item.guid then return end
    if ns.Tracker.ItemKey(info.hyperlink, info.itemID) == item.key then return info end
end

-- A move is not a consumption. Only accept disappearance or the exact expected stack decrease.
function ID.Consumed(item, amount)
    local ok, loc = pcall(C_Item.GetItemLocation, item.guid)
    if not ok or ns.IsSecret(loc) then return false end
    if not loc then return amount == item.stackCount end
    if amount >= item.stackCount or ID.GUID(item.bag, item.slot) ~= item.guid then return false end
    local got, info = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
    return got and ID.Readable(info) and not info.isLocked
        and info.stackCount == item.stackCount - amount
end

local function reconcile(key, now)
    local receipt = receipts[key]
    if not receipt then return end
    if now - receipt.at > MATCH_SECONDS then receipts[key] = nil; return end
    local count = 0
    for _, entry in pairs(fresh) do
        if entry.key == key and now - entry.at <= MATCH_SECONDS then count = count + entry.count end
    end
    -- Several new identical items are safe only if the receipts account for all of them.
    if count ~= receipt.count then return end
    for guid, entry in pairs(fresh) do
        if entry.key == key and now - entry.at <= MATCH_SECONDS then
            -- A deposit into an old stack consumes its own receipt. Otherwise
            -- splitting off old units moments later could claim that receipt.
            if not entry.mixed then
                approved[guid] = {
                    key = key, count = (entry.base or 0) + entry.count,
                    zone = receipt.zone, run = receipt.run, trimmed = receipt.trimmed,
                    hadQuote = receipt.hadQuote or entry.hadQuote, hadDE = receipt.hadDE or entry.hadDE,
                }
            end
            fresh[guid] = nil
        end
    end
    receipts[key] = nil
end

local function observe()
    local current, decreased = {}, {}
    local now = GetTime()
    local admit = ready and session.running and not ID.Blocked() and not ID.CursorBusy()
    for bag = 0, ID.LastBag do
        local slots = C_Container.GetContainerNumSlots(bag)
        if not ns.PlainNum(slots) then return false end
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if ns.IsSecret(info) then return false end
            if info then
                local guid = readGUID(bag, slot)
                if not guid or current[guid] or not ID.Readable(info) then return false end
                local count = info.stackCount
                local key = ns.Tracker.ItemKey(info.hyperlink, info.itemID)
                local record = approved[guid]
                local previous = bags[guid]
                if previous and (previous.key ~= key or previous.count > count) then
                    decreased[previous.key] = true
                end
                if record then
                    if record.key ~= key then
                        approved[guid] = nil
                    elseif count > record.count then
                        -- Suspend the entire stack until a receipt proves every
                        -- additional unit. An old stack can never be the base.
                        approved[guid] = nil
                        if admit then
                            fresh[guid] = {
                                key = key, base = record.count, count = count - record.count, at = now,
                                hadQuote = record.hadQuote, hadDE = record.hadDE,
                            }
                        end
                    else
                        record.count = count
                    end
                elseif admit and not known[guid] then
                    fresh[guid] = { key = key, count = count, at = now }
                elseif fresh[guid] then
                    local waiting = fresh[guid]
                    local added = count - (waiting.base or 0)
                    if waiting.key ~= key or added < waiting.count then
                        fresh[guid] = nil
                    else
                        waiting.count = added
                    end
                elseif admit and previous and previous.key == key and count > previous.count then
                    fresh[guid] = { key = key, base = previous.count, count = count - previous.count, at = now, mixed = true }
                end
                known[guid] = true
                current[guid] = previous or {}
                current[guid].key, current[guid].count = key, count
            end
        end
    end
    -- Reordering slots preserves GUIDs. A split or merge also moves units
    -- out of a stack of this type, so the new units cannot be trusted.
    -- Scan the previous bag contents only, never every past drop of a long farm.
    for guid, previous in pairs(bags) do
        if not current[guid] then decreased[previous.key] = true end
    end
    bags = current
    for key in pairs(decreased) do receipts[key] = nil end
    for guid, entry in pairs(fresh) do
        if not admit or not current[guid] or decreased[entry.key] or now - entry.at > MATCH_SECONDS then fresh[guid] = nil end
    end
    if admit then
        for key in pairs(receipts) do reconcile(key, now) end
    else
        receipts = {}
    end
    if not ID.CursorBusy() then
        for guid in pairs(approved) do
            if not current[guid] then approved[guid] = nil end
        end
    end
    return true
end

local function protectEquipped()
    local pending = ns.db.pendingVendor[ns.CharKey()]
    if not approved and not (pending and next(pending)) then return true end
    for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
        local guid = ID.GUID(nil, slot)
        if guid == nil then return false end
        if guid then
            known[guid], fresh[guid] = true, nil
            if approved then approved[guid] = nil end
            if pending then pending[guid] = nil end
        end
    end
    return true
end

function ID.Refresh()
    if not equipmentReady then equipmentReady = protectEquipped() end
    if not session or session ~= ns.db.session or not approved then return end
    local ok, complete = pcall(observe)
    ready = equipmentReady and ok and complete
    if not ready then fresh, receipts = {}, {} end
end

function ID.Start(s)
    session, approved, ready = s, nil, false
    known, fresh, receipts, bags = {}, {}, {}, {}
    if s and (s.running or s.startedAt) then
        local char = ns.CharKey()
        if type(s.lootGuids) ~= "table" then s.lootGuids = {} end
        if type(s.lootGuids[char]) ~= "table" then s.lootGuids[char] = {} end
        approved = s.lootGuids[char]
    end
    equipmentReady = false
    ID.Refresh()
end

function ID.OnLoot(s, key, qty, zone, run)
    if not ready or session ~= s or ID.Blocked() or not s.running then return end
    local now = GetTime()
    local prev = receipts[key]
    if prev and now - prev.at <= MATCH_SECONDS then
        if prev.zone ~= zone or prev.run ~= run or prev.trimmed then
            receipts[key] = nil -- indistinguishable sources while changing zones
            return
        end
        qty = qty + prev.count
    end
    local entry = s.items[key]
    receipts[key] = {
        count = qty, at = now, zone = zone, run = run,
        hadQuote = entry and entry.hadQuote, hadDE = entry and entry.hadDE,
    }
    -- BAG_UPDATE_DELAYED may precede CHAT_MSG_LOOT or follow it.
    reconcile(key, now)
end

local function context(open, active)
    if active and open == "MERCHANT_SHOW" and next(receipts) then
        -- The last bag notification can trail the conversation with the vendor.
        ID.Refresh()
    end
    -- Take the closing snapshot while receipts are still blocked: a mail,
    -- trade or bank withdrawal may not have sent its delayed bag event yet.
    contexts[open] = true
    fresh, receipts = {}, {}
    if not active then
        ID.Refresh()
        contexts[open] = nil
    end
    ns.Emit("BAG_CONTEXT_CHANGED")
end

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        if session ~= ns.db.session then ID.Start(ns.db.session) end
    end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", ID.Refresh)
    ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
        equipmentReady = protectEquipped()
        if not equipmentReady then ready = false end
    end)
    for open, close in pairs({
        MERCHANT_SHOW = "MERCHANT_CLOSED", TRADE_SHOW = "TRADE_CLOSED", MAIL_SHOW = "MAIL_CLOSED",
        BANKFRAME_OPENED = "BANKFRAME_CLOSED", AUCTION_HOUSE_SHOW = "AUCTION_HOUSE_CLOSED",
    }) do
        ns.RegisterEvent(open, function() context(open, true) end)
        ns.RegisterEvent(close, function() context(open, false) end)
    end
end)
