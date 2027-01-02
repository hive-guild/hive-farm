-- Run with the main suite's isolated Forever fixture. Nothing is sent to a game client.
return function(test, eq, boot)
    local link = "|cff1eff00|Hitem:10002::::::-19:111:60:::::::|h[Boots]|h|r"
    local old = "|cff1eff00|Hitem:10002:999:::::-19:222:60:::::::|h[Boots]|h|r"
    local function gear(owned)
        return { itemID = 10002, stackCount = 1, hyperlink = owned and old or link, isBound = owned or false }
    end
    local function setup(enchanter, db, char, initial)
        local e, n = boot({ enchanter = enchanter, savedDB = db, charName = char, skipWorld = true, locale = "enUS" })
        e.state.items[10002] = { id = 10002, name = "Boots", link = link, quality = 2, icon = 132535, sellPrice = 8000, bindType = 2, classID = 4 }
        e.Auctionator = { Utilities = { DBKeyFromLink = function(l, callback)
            callback(l == link and { "gr:10002:5", "10002" } or { "10002" })
        end }, API = { v1 = {
            -- Ordinary action tests need a real comparison with the
            -- vendor. Tests for missing prices explicitly remove it.
            GetAuctionPriceByItemLink = function(_, l) if l == link then return 3000 end end,
            GetDisenchantPriceByItemLink = function() return 25000 end,
            -- A test that installs a link quote for the boots supplies their
            -- exact variant unless it explicitly simulates a fallback.
            IsAuctionDataExactByItemLink = function(_, l) return l == link end,
        } } }
        e.state.bags[0] = { slots = 16, bagType = 0, items = initial or {} }
        e.FireEvent("PLAYER_ENTERING_WORLD")
        n.HUD.SetShown(true)
        return e, n, e.state.bags[0].items, e.HIVEFarmHUDDisenchantBtn
    end
    local function receipt(e)
        e.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. link .. ".")
    end

    local clam = "|cnIQ1:|Hitem:7973::::::::60:1486::1::1:28:5255:::::|h[Big-mouth Clam]|h|r"
    local function shell(e)
        e.state.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clam, icon = 134433, quality = 1, sellPrice = 46, classID = 15 }
        return { itemID = 7973, stackCount = 1, hyperlink = clam, hasLoot = true, iconFileID = 134433 }
    end

    test("Opening and closing a vendor reuse one bag scan for costs, with fresh checks on click", function()
        local e, n, items = setup(false)
        n.db.prices.deductConsumables = true
        n.Tracker.StartSession()
        items[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local reads, scans, lookups = 0, 0, 0
        local get, quote, scan = e.C_Container.GetContainerItemInfo, e.C_Item.GetItemInfo, n.BagActions.ScanMerchant
        e.C_Container.GetContainerItemInfo = function(...) reads = reads + 1; return get(...) end
        e.C_Item.GetItemInfo = function(...) lookups = lookups + 1; return quote(...) end
        n.BagActions.ScanMerchant = function(...) scans = scans + 1; return scan(...) end
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 1)
        eq(reads, 16, "opening")
        eq(lookups, 1, "the current offer reads its metadata once")
        eq(scans, 1)
        e.state.items[10002].sellPrice = 4000
        eq(n.BagActions.SellBatch(), 0, "a changed price cancels the offer")
        eq(#e.state.soldItems, 0)
        reads, scans = 0, 0
        e.FireEvent("MERCHANT_CLOSED")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        eq(reads, 16, "closing")
        eq(scans, 0, "closing does not build another offer")
        for _, context in ipairs({ "BANKFRAME", "MAIL", "TRADE", "AUCTION_HOUSE" }) do
            e.FireEvent(context .. (context == "BANKFRAME" and "_OPENED" or "_SHOW"))
            reads = 0
            e.FireEvent(context .. "_CLOSED")
            eq(reads, 16, context)
        end
        eq(n.Tracker.GetStats().consumableCopper, 0)
        eq(next(n.Diagnostics), nil)
    end)

    test("Broker locks veto sale, deletion, opening and disenchanting even after a preview", function()
        for _, mode in ipairs({ "sell", "delete", "open", "disenchant" }) do
            local e, n, b, btn = setup(mode == "disenchant")
            local locked = false
            e.BootyBayBrokerAPI = { VERSION = 1, IsPlayerLocked = function(bag, slot)
                if bag == 0 and slot == 1 then return locked end
            end }
            n.db.prices.enabled.bbb = false
            n.Tracker.StartSession()
            if mode == "delete" then
                local gray = "|cff9d9d9d|Hitem:40002::::::::60:::::::|h[Cracked Fang]|h|r"
                e.state.items[40002] = { id = 40002, name = "Cracked Fang", link = gray, quality = 0, sellPrice = 75, bindType = 0, classID = 15 }
                b[1] = { itemID = 40002, stackCount = 1, hyperlink = gray, quality = 0 }
            elseif mode == "open" then
                b[1] = shell(e)
            else
                b[1] = gear()
            end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(b[1].hyperlink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "sell" then
                e.FireEvent("MERCHANT_SHOW")
                eq(#n.BagActions.GetMerchantQueue(), 1)
                locked = true
                eq(n.BagActions.SellBatch(), 0)
                eq(#n.BagActions.ScanMerchant(), 0)
                eq(#e.state.soldItems, 0)
            elseif mode == "delete" then
                local c = assert(n.BagActions.ScanJunk())
                locked = true
                eq(n.BagActions.DropJunk(c), false)
                eq(n.BagActions.ScanJunk(), nil)
                eq(#e.state.deletedItems, 0)
            else
                eq(btn:IsShown(), true, mode)
                eq(btn:GetAttribute("type1"), mode == "open" and "macro" or "spell", mode)
                locked = true
                btn:Click()
                eq(#e.state.secureClicks, 0, mode)
                eq(btn:GetAttribute("type1"), nil)
                eq(#n.Disenchant.Scan(true), 0)
                eq(#n.BagActions.ScanOpenables(), 0)
            end
            assert(b[1] and not e.state.cursorItem)
        end
    end)

    test("Broker locks are read again between individual sales", function()
        local e, n, b = setup(false)
        n.Tracker.StartSession()
        for i = 1, 2 do b[i] = gear(); receipt(e) end
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.BootyBayBrokerAPI = { VERSION = 1, IsPlayerLocked = function() return #e.state.soldItems > 0 end }
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 2)
        n.BagActions.SellBatch()
        eq(#e.state.soldItems, 1)
        assert(b[2])
    end)

    test("Zul'Farrak: one unrelated unreadable slot cannot hide a new clam, vendor loot or disenchant", function()
        for _, fault in ipairs({ "guid", "count", "link", "equipment", "duplicate", "error", "secret" }) do
            local e, n, b, button = setup(false)
            e.state.bags[0].slots = 20
            for bag = 1, 5 do
                e.state.bags[bag] = { slots = bag == 5 and 10 or 16, bagType = bag == 5 and 1 or 0, items = {} }
            end
            for bag = 0, 5 do
                for i = 1, (bag == 5 and 4 or bag == 0 and 14 or 16) do
                    e.state.bags[bag].items[i] = { itemID = 12001, stackCount = 1, hyperlink = "item:12001", quality = 1 }
                end
            end
            local odd = e.state.bags[5].items[4]
            if fault == "guid" then odd.guid = false
            elseif fault == "count" then odd.stackCount = 0
            elseif fault == "link" then e.state.secretValues[odd.hyperlink] = true
            elseif fault == "equipment" then e.state.equipment[9] = { itemID = 99999, guid = false }
            elseif fault == "duplicate" then odd.guid, b[2].guid = "duplicate", "duplicate"
            elseif fault == "secret" then e.state.secretValues[odd] = true
            elseif fault == "error" then
                local get = e.C_Container.GetContainerItemInfo
                e.C_Container.GetContainerItemInfo = function(bag, slot)
                    if bag == 5 and slot == 4 then error("item not ready") end
                    return get(bag, slot)
                end
            end
            b[1] = shell(e) -- identical old clam must never be the target
            n.Tracker.StartSession()
            b[15] = shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetFreeBagSlots(), 5)
            eq(button:IsShown(), true, fault)
            eq(n.BagActions.GetHudAction().item.slot, 15, fault)
            button:Click()
            eq(e.state.secureClicks[1].macro, "/use 0 15", fault)
            b[16] = gear()
            e.FireEvent("BAG_UPDATE_DELAYED")
            receipt(e)
            local offer = n.BagActions.ScanMerchant()
            eq(#offer, 1, fault)
            eq(offer[1].slot, 16, fault)
            e.state.enchanter = true
            e.FireEvent("SPELLS_CHANGED")
            eq(#n.Disenchant.GetQueue(), 1, fault)
            eq(n.Disenchant.GetQueue()[1].slot, 16, fault)
        end
    end)

    test("A missing identity never allows an old item to claim a receipt on recovery", function()
        for _, kind in ipairs({ "bag", "equipped", "unknown", "duplicate" }) do
            local e, n, b = setup(true)
            local item = gear()
            item.guid = false
            if kind == "equipped" then
                e.state.equipment[8] = item
            else
                b[1] = item
                if kind == "unknown" then item.itemID = nil end
                if kind == "duplicate" then b[2] = gear(); item.guid, b[2].guid = "dup", "dup" end
            end
            n.Tracker.StartSession()
            receipt(e)
            item.guid, item.itemID = "restored", 10002
            b[1], b[2], e.state.equipment[8] = item, nil, nil
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, false)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 0, kind)
            eq(#n.BagActions.ScanMerchant(), 0, kind)
            b[2] = gear()
            e.FireEvent("BAG_UPDATE_DELAYED")
            receipt(e)
            eq(#n.Disenchant.GetQueue(), 1, kind)
            eq(n.Disenchant.GetQueue()[1].slot, 2, kind)
        end
    end)

    test("Unlock retries skip only a completed bag read that actually saw the item unlocked", function()
        for _, mode in ipairs({ "ready", "stillLocked", "late", "missingGUID", "set", "itemData" }) do
            local e, n = setup(true)
            local item = gear()
            e.state.bags[1] = { slots = 8, bagType = 0, items = {} }
            e.state.bags[2] = { slots = 8, bagType = 0, items = {} }
            n.Tracker.StartSession()
            item.isLocked = true
            e.state.bags[1].items[1] = item
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 0)
            local reads, get = 0, e.C_Container.GetContainerItemInfo
            e.C_Container.GetContainerItemInfo = function(...) reads = reads + 1; return get(...) end
            local first = #e.state.timers + 1
            item.isLocked = mode == "stillLocked"
            local guid = item.guid
            if mode == "missingGUID" then item.guid = false end
            e.FireEvent("ITEM_UNLOCKED", 1, 1)
            if mode == "set" then e.FireEvent("EQUIPMENT_SETS_CHANGED") end
            if mode == "itemData" then e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true) end
            e.FireEvent("BAG_UPDATE", 0)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "ready" then
                eq(reads, 24, "bag 1 was dirty despite the update naming only bag 0")
                eq(#n.Disenchant.GetQueue(), 1)
            end
            if mode == "late" then e.FireEvent("ITEM_UNLOCKED", 1, 1) end
            item.isLocked, item.guid = false, guid
            reads = 0
            for i = first, #e.state.timers do
                if e.state.timers[i].delay == 0 then e.state.timers[i].cb() end
            end
            if mode == "ready" then eq(reads, 0, "no full scan in the next frame")
            elseif mode == "late" then eq(reads, 8, "incremental unlock scan reads only the dirty bag")
            elseif mode == "itemData" then assert(reads < 32, "approved item data avoids a full bag scan")
            else assert(reads >= 32, mode) end
            eq(#n.Disenchant.GetQueue(), 1, mode)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Container and gear actions recover on unlock and late item data, with no second bag event", function()
        for _, event in ipairs({ "ITEM_UNLOCKED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED" }) do
            local e, n, _, button = setup(false)
            local item = shell(e)
            e.state.bags[5] = { slots = 10, bagType = 1, items = {} }
            n.Tracker.StartSession()
            item.isLocked, item.hasLoot = event == "ITEM_UNLOCKED", false
            e.state.bags[5].items[5] = item
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            eq(button:IsShown(), false, event)
            item.isLocked, item.hasLoot = false, true
            local before = #e.state.timers
            for _ = 1, 2 do
                if event == "ITEM_UNLOCKED" then e.FireEvent(event, 5, 5)
                else e.FireEvent(event, 7973, true) end
            end
            if event ~= "PLAYER_REGEN_ENABLED" then
                eq(#e.state.timers - before, 1, event)
                e.state.timers[before + 1].cb()
            end
            eq(button:IsShown(), true, event)
            eq(n.BagActions.GetHudAction().item.bag, 5, event)
            item.isLocked = true
            button:Click()
            eq(#e.state.secureClicks, 0, event)
        end
        local e, n, b = setup(true)
        n.Tracker.StartSession()
        b[1] = gear()
        b[1].isLocked = true
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 0)
        b[1].isLocked = false
        e.FireEvent("ITEM_UNLOCKED", 0, 1)
        e.state.timers[#e.state.timers].cb()
        eq(#n.Disenchant.GetQueue(), 1)
    end)

    local function zulFarrak(count)
        local e, n, b = setup(false)
        e.state.bags[0].slots = 40
        local m = e.state.items[10002]
        m.bindType, m.quality = 1, 3
        e.state.inInstance, e.state.instanceType, e.state.instanceName, e.state.instanceID = true, "party", "Zul'Farrak", 209
        e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
        n.Tracker.StartSession()
        e.state.now = e.state.now + 180
        for i = 1, count do
            b[i] = gear()
            b[i].isBound = true
            receipt(e)
        end
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.state.now = e.state.now + 20
        e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", true
        e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
        eq(n.db.session.autoPauseReason, "resting")
        eq(#n.BagActions.ScanMerchant(), count)
        return e, n, b
    end

    test("A portal, empty loading screen and city pause preserve verified boss loot across a relog", function()
        local e, n, b = zulFarrak(5)
        e.FireEvent("PLAYER_LEAVING_WORLD")
        e.state.bags[0].items = {}
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("PLAYER_LOGOUT")
        local f, m = boot({ savedDB = n.db, skipWorld = true, locale = "enUS", now = e.state.now + 30 })
        f.state.items[10002] = e.state.items[10002]
        f.state.resting = true
        f.state.bags[0] = { slots = 16, items = b }
        local get = f.C_Container.GetContainerItemInfo
        f.C_Container.GetContainerItemInfo = function() return nil end
        f.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        eq(#m.BagActions.ScanMerchant(), 0)
        f.C_Container.GetContainerItemInfo = get
        f.FireEvent("LOADING_SCREEN_DISABLED")
        f.FireEvent("MERCHANT_SHOW")
        eq(#m.BagActions.GetMerchantQueue(), 5)
        f.HIVEFarmMerchantSellBtn:Click()
        eq(#f.state.soldItems, 5)
    end)

    local function finishLoad(e)
        e.state.now = e.state.now + 3
        for i = 1, #e.state.timers do
            local timer = e.state.timers[i]
            if timer.delay == 1 then timer.cb() end
        end
    end

    test("A cancelled open click refreshes the queue without using a different target", function()
        for _, mode in ipairs({ "lock", "tooltip", "changed", "transient", "combat" }) do
            local e, n, b, btn = setup(false)
            n.Tracker.StartSession()
            b[1], b[2] = shell(e), shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.BagActions.GetHudAction().item.slot, 1)
            btn._scripts.OnMouseDown(btn, "LeftButton")
            if mode == "tooltip" then b[1].tooltipLocked = true else b[1].isLocked = true end
            if mode == "changed" then e.FireEvent("BAG_UPDATE_DELAYED") end
            btn:Click()
            eq(#e.state.secureClicks, 0, mode)
            if mode == "transient" then b[1].isLocked = false end
            if mode == "combat" then e.state.combat = true; e.FireEvent("PLAYER_REGEN_DISABLED") end
            for _, t in ipairs(e.state.timers) do if t.delay == 0 then t.cb() end end
            if mode == "combat" then e.state.combat = false; e.FireEvent("PLAYER_REGEN_ENABLED") end
            local slot = mode == "transient" and 1 or 2
            eq(n.BagActions.GetHudAction().item.slot, slot, mode)
            eq(#e.state.secureClicks, 0, mode)
            btn:Click()
            eq(#e.state.secureClicks, 1, mode)
            eq(e.state.secureClicks[1].macro, "/use 0 " .. slot, mode)
        end
    end)

    test("The HUD waits for a stable bag view before opening a clam after a portal", function()
        for _, order in ipairs({ "chat", "bag", "old", "late" }) do
            local e, n, b, btn = setup(false)
            local meat = "|cffffffff|Hitem:7974::::::::60:::::::|h[Zesty Clam Meat]|h|r"
            e.state.items[7974] = { id = 7974, name = "Zesty Clam Meat", link = meat, quality = 1, sellPrice = 50, classID = 7 }
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function(_, l) if l == meat then return 30 end end
            local function piece()
                return { itemID = 7974, stackCount = 1, hyperlink = meat }
            end
            if order == "old" then b[3] = piece() end
            n.Tracker.StartSession()
            b[1] = shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.BagActions.GetHudAction().item.slot, 1)
            e.FireEvent("PLAYER_LEAVING_WORLD")
            e.state.resting = true
            e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            e.FireEvent("LOADING_SCREEN_DISABLED")
            eq(n.db.session.autoPauseReason, "resting")
            eq(n.BagActions.GetHudAction(), nil, order)
            btn:Click()
            eq(#e.state.secureClicks, 0)
            if order == "late" then e.state.bags[0].items = {} end
            finishLoad(e)
            if order == "late" then
                eq(n.BagActions.GetHudAction(), nil)
                e.state.bags[0].items = b
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            eq(n.BagActions.GetHudAction().item.slot, 1)
            btn:Click()
            eq(#e.state.secureClicks, 1)
            e.FireEvent("LOOT_OPENED", true, true)
            b[1], b[2] = nil, piece()
            if order == "bag" then e.FireEvent("BAG_UPDATE_DELAYED") end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(meat))
            e.FireEvent("LOOT_CLOSED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().itemCopper, 50)
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 1)
            eq(n.BagActions.GetMerchantQueue()[1].slot, 2)
        end
    end)

    test("Keep verified singles through slow empty bags, zero slots, missing GUIDs and late suffix links", function()
        for _, fault in ipairs({ "empty", "bag", "guid", "link", "count", "pending" }) do
            local e, n, b = zulFarrak(5)
            if fault == "pending" then n.Tracker.ResetSession(false) end
            e.FireEvent("PLAYER_LOGOUT")
            local f, m = boot({ savedDB = n.db, skipWorld = true, locale = "enUS", now = e.state.now + 30 })
            f.state.items[10002] = e.state.items[10002]
            f.state.resting = true
            local bag, guids = { slots = 16, items = b }, {}
            if fault == "empty" or fault == "pending" then bag.items = {} end
            if fault == "bag" then bag.items, bag.slots = {}, 0 end
            for i, item in ipairs(b) do
                guids[i] = item.guid
                if fault == "guid" then item.guid = false end
                if fault == "link" then item.hyperlink = nil end
                if fault == "count" then item.stackCount = 0 end
            end
            f.state.bags[0] = { slots = 16, items = {} }
            f.state.bags[1] = bag
            f.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            finishLoad(f)
            f.FireEvent("BAG_UPDATE_DELAYED")
            f.FireEvent("MERCHANT_SHOW")
            eq(#m.BagActions.GetMerchantQueue(), 0, fault)
            for i, item in ipairs(b) do item.guid, item.hyperlink, item.stackCount = guids[i], link, 1 end
            bag.items, bag.slots = b, 16
            f.FireEvent("BAG_UPDATE_DELAYED")
            eq(#m.BagActions.GetMerchantQueue(), 5, fault)
            f.HIVEFarmMerchantSellBtn:Click()
            eq(#f.state.soldItems, 5, fault)
        end
    end)

    test("An old item appearing late after login cannot take a matching new drop's receipt", function()
        for _, enchanter in ipairs({ false, true }) do
            for _, late in ipairs({ false, true }) do
                local e, n, b = setup(enchanter)
                b[1] = gear()
                n.Tracker.StartSession()
                e.FireEvent("PLAYER_LOGOUT")
                local f, m, inv = setup(enchanter, n.db)
                if late then finishLoad(f) end
                inv[1] = b[1]
                f.FireEvent("BAG_UPDATE_DELAYED")
                if not late then finishLoad(f) end
                receipt(f)
                local scan = enchanter and m.Disenchant.GetQueue or m.BagActions.ScanMerchant
                eq(#scan(), 0)
                inv[2] = gear()
                f.FireEvent("BAG_UPDATE_DELAYED")
                eq(#scan(), 1)
                eq(scan()[1].slot, 2)
            end
        end
    end)

    test("The last receipt before a portal or logout survives, a bought back drop stays out of the next batch", function()
        for _, event in ipairs({ "PLAYER_LOGOUT", "PLAYER_LEAVING_WORLD" }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent(event)
            if event == "PLAYER_LEAVING_WORLD" then e.FireEvent("PLAYER_LOGOUT") end
            local f, m, bag = setup(false, n.db, nil, b)
            f.FireEvent("MERCHANT_SHOW")
            eq(#m.BagActions.GetMerchantQueue(), 1)
            local original = bag[1]
            f.HIVEFarmMerchantSellBtn:Click()
            eq(#f.state.soldItems, 1)
            bag[2] = original
            f.FireEvent("BAG_UPDATE_DELAYED")
            eq(#m.BagActions.GetMerchantQueue(), 0)
            eq(f.HIVEFarmMerchantReview, nil)
        end
    end)

    test("A new clam with transiently missing data is matched on unlock in either event order", function()
        for _, fault in ipairs({ "guid", "link", "count", "expired", "bank" }) do
            for _, chatFirst in ipairs({ true, false }) do
                local e, n, b, btn = setup(false)
                b[1] = shell(e)
                n.Tracker.StartSession()
                b[2] = shell(e)
                if fault == "count" then b[2].stackCount = 0
                elseif fault == "link" then b[2].hyperlink = nil
                else b[2].guid = false end
                if chatFirst then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam)) end
                e.FireEvent("BAG_UPDATE_DELAYED")
                if not chatFirst then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam)) end
                eq(btn:IsShown(), false, fault)
                if fault == "expired" then e.state.now = e.state.now + 4 end
                if fault == "bank" then e.FireEvent("BANKFRAME_OPENED"); e.FireEvent("BANKFRAME_CLOSED") end
                b[2].stackCount, b[2].hyperlink = 1, clam
                if b[2].guid == false then b[2].guid = "New-clam" end
                e.FireEvent("ITEM_UNLOCKED", 0, 2)
                e.state.timers[#e.state.timers].cb()
                eq(btn:IsShown(), fault ~= "expired" and fault ~= "bank", fault)
                if btn:IsShown() then eq(n.BagActions.GetHudAction().item.slot, 2) end
            end
        end
    end)

    local function recover(count, change, enchanter)
        local e, n, b = zulFarrak(count)
        n.db.session.lootGuids[n.CharKey()] = {}
        n.db.session.lootReview = nil -- existing run saved before the review feature
        if change then change(e, n, b) end
        local f, m = boot({ savedDB = n.db, skipWorld = true, locale = "enUS", enchanter = enchanter, now = e.state.now + 5 })
        f.Auctionator = e.Auctionator
        f.state.items[10002] = e.state.items[10002]
        f.state.bags[0] = { slots = 40, items = b }
        f.state.resting = true
        f.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        f.MerchantFrame:Show()
        f.FireEvent("MERCHANT_SHOW")
        eq(#m.BagActions.GetMerchantQueue(), 0)
        eq(m.BagActions.SellBatch(), 0, "ordinary sale never infers permissions from counts")
        return f, m, b, f.HIVEFarmMerchantSellBtn
    end

    test("Vendor reasons survive late item data without following the cursor to another tooltip", function()
        local e, n, _, button = recover(2)
        local callback, tip = nil, e.GameTooltip
        e.Enum = e.Enum or {}
        e.Enum.TooltipDataType = { Item = 0 }
        e.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn)
            eq(kind, 0)
            eq(callback, nil)
            callback = fn
        end }
        function tip:SetBagItem()
            self:ClearLines()
            self:AddLine("Item")
            callback(self)
        end
        button:Click()
        local row = e.HIVEFarmMerchantReview.rows[1]
        row._scripts.OnEnter(row)
        eq(#tip.lines, 2)
        tip:SetBagItem()
        eq(#tip.lines, 2)
        eq(tip.lines[2], n.L.MERCHANT_BOUND_REASON)
        tip:SetOwner(button, "ANCHOR_RIGHT")
        tip:SetBagItem()
        eq(#tip.lines, 1)
        row._scripts.OnLeave(row)
        eq(tip:IsOwned(button), true)
    end)

    test("Unmatched soulbound drops require individual selection, then a separate 12-stack merchant click", function()
        local e, n, b, button = recover(38)
        eq(button.label:GetText(), n.L.MERCHANT_REVIEW)
        eq(button.value:GetText(), "38 to check")
        button:Click()
        local p = e.HIVEFarmMerchantReview
        eq(p:IsShown(), true)
        eq(p.apply._disabled, true)
        p.apply:Click()
        eq(next(p.picks), nil)
        p.rows[1]:Click()
        p.rows[1].toggle:Click()
        eq(next(p.picks), nil)
        eq(p.note:GetText(), n.L.MERCHANT_PAGES_HINT)
        eq(p.rows[1].group:GetText(), n.L.MERCHANT_BOUND_GROUP)
        eq(p.rows[1].toggle.ico:IsShown(), false)
        p.rows[1]._scripts.OnEnter(p.rows[1])
        assert(table.concat(e.GameTooltip.lines):find(n.L.MERCHANT_BOUND_REASON, 1, true))
        for i = 1, 8 do p.rows[i]:Click() end
        eq(p.rows[1].toggle.ico:IsShown(), true)
        eq(p.rows[1].toggle.ico._farmGlyph, "check")
        p.next._scripts.OnEnter(p.next)
        eq(e.GameTooltip.lines[1], n.L.NAV_NEXT .. " 2 / 5")
        p.next:Click("RightButton")
        eq(p.page, 5)
        eq(e.GameTooltip:IsOwned(p.next), false)
        p.next._scripts.OnLeave(p.next)
        p.prev:Click("RightButton")
        eq(p.page, 1)
        eq(p.rows[1].toggle.ico:IsShown(), true)
        eq(#e.state.soldItems, 0)
        p.next:Click()
        for i = 1, 5 do p.rows[i].toggle:Click() end
        p.prev:Click()
        eq(p.apply.label:GetText(), "Add to offer (13)")
        p.apply._scripts.OnEnter(p.apply)
        local tip = table.concat(e.GameTooltip.lines, " ")
        assert(tip:find(n.L.MERCHANT_FIRST_STACKS:format(12), 1, true))
        assert(tip:find(n.L.TIP_MERCHANT_MORE_READY:format(1), 1, true))
        assert(tip:find(n.L.MERCHANT_PICKED_VALUE, 1, true))
        assert(tip:find(p.total:GetText(), 1, true))
        eq(#n.BagActions.GetMerchantQueue(), 0)
        p.apply:Click()
        eq(e.GameTooltip:IsOwned(p.apply), false)
        eq(p:IsShown(), false)
        eq(#e.state.soldItems, 0)
        eq(button.count:GetText(), "12/13")
        eq(n.LootIdentity.Owns(b[1].guid, n.Tracker.ItemKey(link, 10002), 1), false)
        button:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#e.state.soldItems, 12)
        eq(button.count:GetText(), "1×")
        button:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#e.state.soldItems, 13)
        eq(button.value:GetText(), "25 to check")
        for _, it in ipairs(e.state.soldItems) do assert(it.slot <= 13) end
        button:Click()
        p.rows[1]:Click()
        p.apply:Click()
        e.FireEvent("MERCHANT_CLOSED")
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0, "cannot carry consent to another visit")
        eq(#n.Disenchant.GetQueue(), 0)
    end)

    test("Review cannot bypass protection, a new price, character ownership or an item replacement", function()
        for _, fault in ipairs({ "changed", "enchanted", "quest", "epic", "unbound", "set", "alt", "extra", "de", "removed", "skipped" }) do
            local e, n, b, btn = recover(1, function(env, ns, bag)
                if fault == "enchanted" then bag[1].hyperlink = old end
                if fault == "quest" then bag[1].questInfo = { isQuestItem = true } end
                if fault == "epic" then env.state.items[10002].quality = 4 end
                if fault == "unbound" then bag[1].isBound = false end
                if fault == "set" then bag[1].inSet = true end
                if fault == "alt" then ns.db.runHistory[1].owner = "Other" end
                if fault == "extra" then bag[2] = gear(); bag[2].isBound = true end
                if fault == "skipped" then ns.Disenchant.SkipItem(ns.Tracker.ItemKey(link, 10002)) end
            end, fault == "de")
            btn:Click()
            if fault == "changed" or fault == "removed" then
                local p = e.HIVEFarmMerchantReview
                p.rows[1]:Click()
                p.apply:Click()
                eq(#n.BagActions.GetMerchantQueue(), 1)
                if fault == "changed" then b[1] = gear(); b[1].isBound = true
                else n.Tracker.RemoveItem(n.Tracker.ItemKey(link, 10002)) end
                btn:Click()
            else
                eq(e.HIVEFarmMerchantReview, nil, fault)
            end
            eq(#e.state.soldItems, 0, fault)
        end
    end)

    test("A new enchant or saved equipment set between press and click protects the identical GUID", function()
        for _, enchanter in ipairs({ true, false }) do
            for _, mode in ipairs({ "enchant", "outfit", "set-error" }) do
                local e, n, b, btn = setup(enchanter)
                n.Tracker.StartSession()
                b[1] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                if not enchanter then
                    e.FireEvent("MERCHANT_SHOW")
                    btn = e.HIVEFarmMerchantSellBtn
                    eq(#n.BagActions.GetMerchantQueue(), 1)
                else eq(#n.Disenchant.GetQueue(), 1) end
                btn._scripts.OnMouseDown(btn, "LeftButton")
                if mode == "enchant" then b[1].hyperlink = old
                elseif mode == "outfit" then b[1].inSet = true
                else e.C_Container.GetContainerItemEquipmentSetInfo = function() error("unknown") end end
                btn:Click()
                eq(#e.state.secureClicks, 0)
                eq(#e.state.soldItems, 0)
                eq(#n.Disenchant.Scan(), 0)
                eq(#n.BagActions.ScanMerchant(), 0)
            end
        end
    end)

    test("Changed review rows and temporary price or outfit protection revoke the selection for good", function()
        for _, mode in ipairs({ "open", "applied", "price", "override" }) do
            local e, n, b, btn = recover(2)
            btn:Click()
            local p = e.HIVEFarmMerchantReview
            p.rows[1]:Click()
            if mode ~= "open" then p.apply:Click(); eq(#n.BagActions.GetMerchantQueue(), 1) end
            if mode == "price" or mode == "override" then
                if mode == "override" then n.Tracker.ToggleVendorOverride(n.Tracker.ItemKey(link, 10002), 10002) end
                e.state.enchanter = true
                e.FireEvent("SPELLS_CHANGED")
            else b[1].inSet = true end
            if mode == "open" then p.apply:Click() else btn:Click() end
            eq(p:IsShown(), false)
            eq(#e.state.soldItems, 0)
            eq(#n.BagActions.ScanMerchant(), 0)
            b[1].inSet, e.state.enchanter = false, false
            e.FireEvent("SPELLS_CHANGED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.BagActions.GetMerchantQueue(), 0, mode)
            eq(btn._review, true)
            btn:Click()
            eq(next(p.picks), nil)
        end
    end)

    test("An older save never offers the surplus copy after a sale or a worn item after reload", function()
        for _, mode in ipairs({ "surplus", "worn", "legacy" }) do
            local e, n, b = zulFarrak(1)
            if mode == "surplus" then
                b[2] = gear(); b[2].isBound = true
                n.db.session.lootReview = nil
            elseif mode == "worn" then
                e.state.equipment[8], b[1] = b[1], nil
                e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, true)
                b[1], e.state.equipment[8] = e.state.equipment[8], nil
                e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, false)
                e.FireEvent("BAG_UPDATE_DELAYED")
            else
                n.db.session.lootGuids, n.db.session.lootReview = nil, nil
            end
            local f, m = boot({ savedDB = n.db, skipWorld = true, locale = "enUS", now = e.state.now + 3 })
            f.state.items[10002] = e.state.items[10002]
            f.state.bags[0] = { slots = 16, items = b }
            f.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            local btn = f.HIVEFarmMerchantSellBtn
            if mode == "surplus" then
                eq(#m.BagActions.GetMerchantQueue(), 1)
                btn:Click()
                f.FireEvent("BAG_UPDATE_DELAYED")
                eq(#f.state.soldItems, 1)
                eq(f.state.soldItems[1].slot, 1)
            end
            eq(#m.BagActions.GetMerchantQueue(), 0)
            eq(btn._review, mode == "legacy", mode)
        end
    end)

    local function loginWithBoots(enchanter, name, db, items)
        local e, n, b = setup(enchanter, db, name, items)
        e.state.items[10002].bindType = 1
        e.Auctionator.API.v1.GetDisenchantPriceByItemLink = function() return 50000 end
        e.FireEvent("AUCTION_HOUSE_CLOSED")
        return e, n, b
    end

    test("0.9.7 keeps BoP values through an auction scan on a different character", function()
        local key, zone, at, owner = "item:10002:-19", "inst:209", 1700000000, "Farm-ForeverEU"
        for _, when in ipairs({ "parked", "unknown", "both", "unknownBoth", "unknownBagsFirst" }) do
            for _, enchanter in ipairs({ true, false }) do
                -- The 0.9.7 session format predates lootGuids, run.owner and
                -- per-looter estimates. The saved source was ATR-DE or VND.
                local value = enchanter and 47500 or 8000
                local row = { count = 1, id = 10002, key = key, lastAt = at, link = link,
                    name = "Boots", quality = 2, source = enchanter and "ATR-DE" or "VND",
                    totalValue = value, unitValue = value, zoneKey = zone, zoneCounts = { [zone] = 1 } }
                local db = { schema = 3, session = {
                    running = true, startedAt = at, elapsed = 150, itemCopper = value, items = { [key] = row },
                    recent = { { key = key, link = link, qty = 1, at = at } },
                } }
                local unknown = when:find("unknown", 1, true) ~= nil
                if not unknown then
                    db.run = { char = "Farm", key = "209", name = "Zul'Farrak", instanceID = 209,
                        loggedOutAt = at + 150, elapsed = 150, hadActivity = true, items = { [key] = 1 } }
                    db.activeInstances = { [owner] = { instanceID = 209, name = "Zul'Farrak", inside = true,
                        dirty = true, counted = true, enteredAt = at, loggedOutAt = at + 150 } }
                end
                local a, x, ab = loginWithBoots(not enchanter, "Bank", db)
                eq(x.Tracker.GetStats().gross, value, when)
                eq(x.Prices.Evaluate(link, 10002), 55500 - value)
                if when ~= "unknown" and when ~= "parked" then
                    finishLoad(a)
                    ab[1] = gear()
                    ab[1].isBound = true
                    if when == "unknownBagsFirst" then a.FireEvent("BAG_UPDATE_DELAYED") end
                    receipt(a)
                    eq(x.Tracker.GetStats().gross, 55500, when)
                    a.FireEvent("BAG_UPDATE_DELAYED")
                    a.FireEvent("AUCTION_HOUSE_CLOSED")
                    eq(x.Tracker.GetStats().gross, 55500)
                    eq(#x.Tracker.GetSortedItems(), 2)
                end
                a.FireEvent("PLAYER_LOGOUT")
                local f, y = loginWithBoots(enchanter, "Farm", x.db)
                f.FireEvent("LOADING_SCREEN_DISABLED")
                if not unknown then eq(y.Tracker.GetRunHistory()[1].copper, value, when) end
                eq(#y.BagActions.ScanMerchant(), 0)
                eq(#y.Disenchant.GetQueue(), 0)
            end
        end
    end)

    test("Only complete equipment links can create exact permanent vendor rules", function()
        local plain = "|cff1eff00|Hitem:10002::::::::60:::::::|h[Boots]|h|r"
        local eagle = "|cnIQ2:|Hitem:10002::::::::14:1485::1:1:12718:1:28:5239:::::|h[Boots of the Eagle]|h|r"
        local short = "|Hitem:10002|h[Boots]|h"
        local cases = {
            { "[Boots]" }, { short }, { short, false, "cold" }, { short, false, "legacy" },
            { short, false, "oldRC" }, { short, false, "white" }, { short, false, "mixed" },
            { "|Hitem:10002::::::-19:111:60|h[Boots]|h" },
            { "|Hitem:10002::::::::14:1485::1:1|h[Boots]|h" },
            { "|Hitem:10002::::::::14:1485::1:2:12718|h[Boots]|h" },
            { "|Hitem:10002::::::::14:1485::1:bad|h[Boots]|h" },
            { plain, true }, { link, true }, { eagle, true }, { short, true, "cloth" },
        }
        for _, t in ipairs(cases) do
            local message, allowed, mode = t[1], t[2] == true, t[3]
            local e, n = setup(false)
            n.Tracker.StartSession()
            local meta = e.state.items[10002]
            if mode == "white" then meta.quality = 1 end
            if mode == "cloth" then meta.quality, meta.classID = 1, 7 end
            if mode == "cold" then e.state.items[10002] = nil end
            if mode == "mixed" then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(plain)) end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(message))
            local row = assert(n.Tracker.GetSortedItems()[1])
            if mode == "legacy" or mode == "oldRC" then
                e.FireEvent("PLAYER_LOGOUT")
                row.ambiguousVariant = nil
                local s = n.db.session
                if mode == "legacy" then s.looters, s.lootGuids, s.gearOwners, row.looter = nil, nil, nil, nil end
                e, n = setup(false, n.db)
                row = n.Tracker.GetSortedItems()[1]
            elseif mode == "cold" then
                eq(row.ambiguousVariant, true, "unresolved equipment")
                e.state.items[10002] = meta
                e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
            end
            local result = n.Tracker.ToggleVendorOverride(row.key, row.id)
            eq(result, allowed, mode or message)
            eq(not row.ambiguousVariant, allowed, mode or message)
            if not allowed then
                eq(n.Prices.IsVendorOverride(10002, "item:10002:0"), false)
                n.Tracker.ResetSession(true)
                e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end
                local bag = e.state.bags[0].items
                bag[1] = { itemID = 10002, stackCount = 1, hyperlink = plain, isBound = false }
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(plain))
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.FireEvent("MERCHANT_SHOW")
                eq(#n.BagActions.GetMerchantQueue(), 0, mode or message)
            end
        end
    end)

    test("A numeric rule never activates a truncated gear link, including a live bag action", function()
        local e, n, b = setup(false)
        local item = "|Hitem:10002::::::::14:1485::1:1|h[Boots]|h"
        n.db.prices.vendorOverrides = { [10002] = true }
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end
        n.Tracker.StartSession()
        b[1] = gear()
        b[1].hyperlink = item
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(item))
        e.FireEvent("BAG_UPDATE_DELAYED")
        local row = n.Tracker.GetSortedItems()[1]
        eq(row.ambiguousVariant, true)
        eq(n.Prices.HasEntryRule(row), false)
        eq(row.unitValue, 95000)
        n.Window.Show("session")
        local checked
        for _, page in ipairs(e.state.frames) do
            if page.lootRows and page.slotRows then
                local shown = page.lootRows[1]
                shown:ShowLootTip()
                eq(select(2, page.LootHints(shown._entry)), n.L.TIP_RULE_UNCLEAR)
                eq(shown._badgeTxt, n.L.SRC_CHIP_AH)
                shown:Click()
                assert(e.HIVEFarmItemPriceMenu and e.HIVEFarmItemPriceMenu:IsShown())
                e.HIVEFarmItemPriceMenu.sessionBtn:Click()
                eq(row.unitValue, 8000)
                shown:Click()
                e.HIVEFarmItemPriceMenu.sessionBtn:Click()
                eq(row.unitValue, 95000)
                checked = true
                break
            end
        end
        eq(checked, true)
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.SellBatch(), 0)
        eq(n.Prices.IsVendorOverride(10002, "item:10002:0"), true)
    end)

    test("0.9.7 sale rules follow a single bonus link and refuse combined legacy variants", function()
        local eagle = "|cnIQ2:|Hitem:10002::::::::14:1485::1:1:12718:1:28:5239:::::|h[Boots of the Eagle]|h|r"
        local key = "item:10002:0"
        for _, mode in ipairs({ "single", "mixed", "baseFirst", "short" }) do
            local qty = (mode == "single" or mode == "short") and 1 or 2
            local item = mode == "baseFirst" and eagle:gsub(":1:12718:", "::") or eagle
            if mode == "short" then item = "item:10002" end
            local entry = { key = key, id = 10002, link = item, count = qty, name = "Boots", quality = 2,
                source = "VND", unitValue = 8000, totalValue = qty * 8000, lastAt = 1700000100, zoneCounts = { ["inst:209"] = qty } }
            local db = { schema = 3, session = { running = true, startedAt = 1700000000, elapsed = 150,
                items = { [key] = entry }, recent = { { key = key, link = item, qty = qty } } },
                run = { char = "Farm", name = "Zul'Farrak", key = "209", instanceID = 209,
                    loggedOutAt = 1700000150, elapsed = 150, hadActivity = true, items = { [key] = qty } },
                activeInstances = { ["Farm-ForeverEU"] = { instanceID = 209, name = "Zul'Farrak", inside = true,
                    enteredAt = 1700000000, loggedOutAt = 1700000150, counted = true, dirty = true } } }
            local a, x = setup(false, db, "Bank")
            local row = x.Tracker.GetSortedItems()[1]
            local exact = x.Tracker.ItemKey(eagle, 10002)
            eq(x.db.session.recent[1].key, row.key)
            eq(x.db.parkedRuns["Farm-ForeverEU"].items[row.key], qty, mode)
            eq(x.Tracker.ToggleVendorOverride(row.key, 10002), mode == "single", mode)
            eq(x.Prices.IsVendorOverride(10002, exact), mode == "single", mode)
            eq(x.Prices.IsVendorOverride(10002, "item:10002:0:b12722"), false)
            eq(x.Prices.IsVendorOverride(10002, key), false)
            eq(x.Prices.IsVendorOverride(10002), false)
            if mode ~= "single" then
                x.Window.Show("session")
                for _, page in ipairs(a.state.frames) do
                    if page.lootRows and page.slotRows then
                        page.lootRows[1]:ShowLootTip()
                        eq(select(2, page.LootHints(page.lootRows[1]._entry)), x.L.TIP_RULE_UNCLEAR)
                        break
                    end
                end
            end
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = setup(false, x.db, "Farm")
            f.FireEvent("LOADING_SCREEN_DISABLED")
            eq(y.Tracker.GetRunHistory()[1].copper, qty * 8000, mode)
        end
    end)

    test("An exact sale rule never reprices a combined 0.9.7 gear row", function()
        for _, mode in ipairs({ "base", "bonus", "alt", "already", "knownOwner" }) do
            local base = "|cnIQ2:|Hitem:10002::::::::14:1485::1::1:28:5239:::::|h[Boots]|h|r"
            local eagle = "|cnIQ2:|Hitem:10002::::::::14:1485::1:1:12718:1:28:5239:::::|h[Boots of the Eagle]|h|r"
            local item = (mode == "base" or mode == "knownOwner") and base or eagle
            local key = "item:10002:0"
            local entry = { key = key, id = 10002, link = item, count = 2, name = "Boots", quality = 2,
                source = "ATR", unitValue = 95000, totalValue = 190000, lastAt = 1700000100, zoneCounts = {} }
            local db = { schema = 3, session = { running = true, startedAt = 1700000000, elapsed = 150,
                items = { [key] = entry }, recent = { { key = key, link = item, qty = 2 } } } }
            if mode == "knownOwner" then
                db.run = { char = "Farm", name = "Zul'Farrak", key = "209", instanceID = 209,
                    loggedOutAt = 1700000150, elapsed = 150, hadActivity = true, items = { [key] = 2 } }
                db.activeInstances = { ["Farm-ForeverEU"] = { instanceID = 209, name = "Zul'Farrak", inside = true,
                    enteredAt = 1700000000, loggedOutAt = 1700000150, counted = true, dirty = true } }
            end
            local e, n, b = setup(false, db, "Farm")
            local function prices(env, source)
                env.Auctionator.Utilities.DBKeyFromLink = function(_, callback) callback({ "gr:10002:5", "10002" }) end
                env.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return source end
                env.Auctionator.API.v1.IsAuctionDataExactByItemLink = function() return true end
            end
            finishLoad(e)
            prices(e, 100000)
            local exact = n.Tracker.ItemKey(item, 10002)
            if mode == "already" then n.Prices.ToggleVendorOverride(10002, exact) end
            b[1] = gear()
            b[1].hyperlink = item
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(item))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode ~= "already" then eq(n.Tracker.ToggleVendorOverride(exact, 10002), true) end
            if mode == "alt" then
                e.FireEvent("PLAYER_LOGOUT")
                e, n = setup(true, n.db, "Alt")
                prices(e, 100000)
            end
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            local oldRow = n.db.session.items[key .. "@legacy"]
            local current = n.db.session.items[exact]
            eq(oldRow.ambiguousVariant, true)
            eq(oldRow.count, 2, mode)
            eq(current.count, 1, mode)
            eq(current.unitValue, 8000, mode)
            eq(n.Prices.IsVendorOverride(10002, oldRow.key), false)
            eq(oldRow.source, "ATR", mode)
            eq(oldRow.unitValue, 95000, mode)
            eq(n.Tracker.GetStats().itemCopper, 198000, mode)
            n.Tracker.ToggleForceVendorItem(oldRow.key)
            eq(n.Tracker.GetStats().itemCopper, 24000, mode)
            n.Tracker.ToggleForceVendorItem(oldRow.key)
            eq(n.Tracker.GetStats().itemCopper, 198000, mode)
            eq(#n.BagActions.ScanMerchant(), mode == "alt" and 0 or 1)
        end
    end)

    test("Filtered loot remembers late prices without reappearing in the totals or sale review", function()
        for _, when in ipairs({ "cold", "update", "coldUpdate", "relogin", "refreshCold", "low", "noSource", "white" }) do
            local e, n, b = setup(false, nil, "Farm")
            n.db.prices.minQuality = 3
            local key, meta = n.Tracker.ItemKey(link), e.state.items[10002]
            if when == "white" then meta.quality = 1 end
            local price
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return price end
            n.Tracker.StartSession()
            local cold = when ~= "update" and when ~= "refreshCold"
            if cold then e.state.items[10002] = nil end
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if when ~= "coldUpdate" and when ~= "noSource" then price = when == "low" and 3000 or 100000 end
            if cold then
                e.state.items[10002] = meta
                e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
            end
            if when == "refreshCold" then e.state.items[10002] = nil end
            if not cold or when == "coldUpdate" then
                price = 100000
                e.FireEvent("AUCTION_HOUSE_CLOSED")
            end
            if when == "refreshCold" then
                e.state.items[10002] = meta
                e.FireEvent("GET_ITEM_INFO_RECEIVED", 10002, true)
            end
            local row = n.db.session.items[key]
            eq(row.count, 0)
            eq(row.filteredCount, 1)
            eq(n.Tracker.GetStats().itemCopper, 0)
            eq(#n.Tracker.GetSortedItems(), 0)
            if when == "relogin" then
                e.FireEvent("PLAYER_LOGOUT")
                e, n = setup(false, n.db, "Farm", b)
                finishLoad(e)
            end
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() end
            e.FireEvent("MERCHANT_SHOW")
            local button = e.HIVEFarmMerchantSellBtn
            local review = button.label:GetText() == n.L.MERCHANT_REVIEW_PRICE
            eq(review, when == "noSource", when)
            eq(row.hadQuote, when == "low" or when ~= "noSource" and "high" or nil, when)
            eq(row.quality, meta.quality, when)
            eq(row.source, (when == "noSource" or when == "low") and "VND" or "ATR", when)
            eq(row.totalValue, 0, when)
            eq(#n.BagActions.GetMerchantQueue(), 0, when)
            eq(n.BagActions.SellBatch(), 0, when)
        end
    end)

    test("A cold item cache retries a price refresh and a one-session vendor click", function()
        for _, when in ipairs({ "refresh", "vendor", "legacy", "reload", "unforce" }) do
            local e, n, b = loginWithBoots(true, "Farm")
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].isBound = true
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local key = n.Tracker.ItemKey(link)
            eq(n.Tracker.GetStats().gross, 47500)
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = loginWithBoots(false, "Bank", n.db)
            local meta = a.state.items[10002]
            local row = x.db.session.items[key]
            if when == "legacy" then row.vendorPrice = nil end
            a.state.items[10002] = nil
            a.Auctionator.API.v1.GetDisenchantPriceByItemLink = function() return 80000 end
            a.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(x.Tracker.GetStats().gross, 47500)
            if when == "reload" then
                a.FireEvent("PLAYER_LOGOUT")
                a, x = setup(false, x.db, "Bank")
                a.Auctionator.API.v1.GetDisenchantPriceByItemLink = function() return 80000 end
            elseif when ~= "refresh" then
                x.Tracker.ToggleForceVendorItem(key)
                assert(x.Tracker.GetStats().gross > 0, "a missing vendor price is not zero gold")
                if when == "unforce" then x.Tracker.ToggleForceVendorItem(key) end
            end
            meta.sellPrice = 20000
            a.state.items[10002] = meta
            a.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, false)
            a.FireEvent("GET_ITEM_INFO_RECEIVED", 10002, true)
            local value = (when == "vendor" or when == "legacy") and 20000 or 76000
            eq(x.Tracker.GetStats().gross, value, when)
            eq(x.db.session.recent[1].totalValue, value)
            eq(row.pendingRevalue, nil)
            eq(#x.BagActions.ScanMerchant(), 0)
        end
    end)

    test("New on an alt preserves verified offers, never a replacement or a withdrawn rule", function()
        local allowed = { sale = true, rule = true, bound = true, loading = true, leaving = true, altLoot = true }
        for _, mode in ipairs({ "sale", "rule", "bound", "loading", "leaving", "altLoot",
            "changedGUID", "changedVariant", "changedStack", "withdrawn", "removed", "skipped",
            "better", "noPrice", "set", "disenchant", "sold", "upgraded" }) do
            local ench = mode == "disenchant"
            local e, n, b = setup(ench, nil, "Farm")
            n.Tracker.StartSession()
            local owner, key = n.CharKey(), n.Tracker.ItemKey(link)
            b[1] = gear()
            b[1].guid = "VerifiedFarmDrop"
            if mode == "bound" then
                e.state.items[10002].bindType, e.state.items[10002].quality = 1, 3
                b[1].isBound = true
            end
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "rule" or mode == "withdrawn" then eq(n.Tracker.ToggleVendorOverride(key, 10002), true) end
            if mode == "skipped" then n.Disenchant.SkipItem(key) end
            if mode == "sold" then
                e.FireEvent("MERCHANT_SHOW")
                eq(n.BagActions.SellBatch(), 1)
                e.FireEvent("BAG_UPDATE_DELAYED")
                b[1] = gear()
                b[1].guid = "VerifiedFarmDrop"
                e.FireEvent("MERCHANT_CLOSED")
            end
            if mode == "leaving" then e.FireEvent("PLAYER_LEAVING_WORLD") end
            e.FireEvent("PLAYER_LOGOUT")
            local a, x, ab = setup(false, n.db, "Bank")
            if mode == "removed" then x.Tracker.RemoveItem(key) end
            x.Tracker.ResetSession(mode == "altLoot")
            eq(#x.BagActions.ScanMerchant(), 0, "the alt cannot sell the farmer's item")
            if mode == "withdrawn" then eq(x.Tracker.ToggleVendorOverride(key, 10002), false) end
            if mode == "altLoot" then
                ab[1] = gear()
                receipt(a)
                a.FireEvent("BAG_UPDATE_DELAYED")
            end
            a.FireEvent("PLAYER_LOGOUT")
            if mode == "changedGUID" then b[1].guid = "DifferentBoots" end
            if mode == "changedVariant" then b[1].hyperlink = link:gsub("%-19:", "-20:") end
            if mode == "changedStack" then b[1].stackCount = 2 end
            if mode == "upgraded" then b[1].hyperlink = old end
            local f, y, bag = setup(ench, x.db, "Farm", mode == "loading" and {} or b)
            if mode == "loading" then bag[1] = b[1]; f.FireEvent("BAG_UPDATE_DELAYED") end
            if mode == "bound" then f.state.items[10002].bindType, f.state.items[10002].quality = 1, 3 end
            if mode == "set" then f.C_Container.GetContainerItemEquipmentSetInfo = function() return true end end
            if mode == "better" or mode == "rule" then f.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end end
            if mode == "noPrice" then f.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return nil end end
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            local queue = y.BagActions.GetMerchantQueue()
            eq(#queue, allowed[mode] and 1 or 0, mode)
            if allowed[mode] then
                eq(queue[1].guid, "VerifiedFarmDrop", mode)
                eq(queue[1].fromSession, false, mode)
                eq(y.BagActions.SellBatch(), 1, mode)
                f.FireEvent("BAG_UPDATE_DELAYED")
                eq(y.db.pendingVendor[owner].VerifiedFarmDrop, nil, mode)
                eq(y.Tracker.GetStats().itemCopper, mode == "altLoot" and 8000 or 0, mode)
            else
                eq(y.BagActions.SellBatch(), 0, mode)
            end
        end
    end)

    test("A live vendor offer survives New on an alt with a different auction price", function()
        for _, mode in ipairs({ "dropped", "alt", "recovered", "outage", "rejected", "never", "removed" }) do
            local e, n, b = setup(false, nil, "Farm")
            n.Tracker.StartSession()
            local owner, key = n.CharKey(), n.Tracker.ItemKey(link)
            local quote = mode == "alt" and 3000 or 100000
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return quote end
            b[1] = gear()
            b[1].guid = "VerifiedSale"
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.db.session.items[key].source, mode == "alt" and "VND" or "ATR", mode)
            quote = 3000
            if mode ~= "never" then
                e.FireEvent("MERCHANT_SHOW")
                eq(#n.BagActions.GetMerchantQueue(), 1, mode)
                if mode == "rejected" then
                    quote = 100000
                    eq(#n.BagActions.ScanMerchant(), 0)
                end
                e.FireEvent("MERCHANT_CLOSED")
            end
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = setup(false, n.db, "Bank")
            if mode == "alt" or mode == "outage" then
                a.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end
                a.FireEvent("AUCTION_HOUSE_CLOSED")
            end
            if mode == "removed" then x.Tracker.RemoveItem(key) end
            if mode ~= "removed" then eq(x.db.session.items[key].source, "ATR", mode) end
            x.Tracker.ResetSession(false)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = setup(false, x.db, "Farm", b)
            if mode == "outage" then f.Auctionator.API.v1.GetAuctionPriceByItemLink = function() end end
            if mode == "recovered" then f.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end end
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            local count = #y.BagActions.GetMerchantQueue()
            local want = (mode == "dropped" or mode == "alt") and 1 or 0
            eq(count, want, mode)
            eq(y.BagActions.SellBatch(), want, mode)
            if want > 0 then eq(y.db.pendingVendor[owner].VerifiedSale, nil) end
        end
    end)

    test("A new quote on the alt can make a previously expensive item eligible", function()
        for _, when in ipairs({ "cheaper", "still expensive", "lost", "disabled", "stale",
            "unchanged", "on farm", "unlisted", "rebound" }) do
            local e, n, b = setup(false, nil, "Farm")
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].guid = "VerifiedSale"
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 0)
            e.FireEvent("MERCHANT_CLOSED")
            if when == "on farm" then
                e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 3000 end
                e.FireEvent("AUCTION_HOUSE_CLOSED")
            end
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = setup(false, n.db, "Bank")
            if when == "still expensive" then a.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end end
            if when == "disabled" then a.Auctionator = nil end
            if when == "unlisted" then a.Auctionator.API.v1.GetAuctionPriceByItemLink = function() end end
            if when == "stale" then a.Auctionator.API.v1.GetAuctionAgeByItemLink = function() return 500 end end
            if when ~= "unchanged" and when ~= "on farm" then a.FireEvent("AUCTION_HOUSE_CLOSED") end
            x.Tracker.ResetSession(false)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = setup(false, x.db, "Farm", b)
            if when == "lost" or when == "disabled" or when == "unlisted" then f.Auctionator = nil end
            if when == "rebound" then f.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end end
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            local count = #y.BagActions.GetMerchantQueue()
            local expected = (when == "cheaper" or when == "on farm") and 1 or 0
            eq(count, expected, when)
            eq(y.BagActions.SellBatch(), expected, when)
        end
    end)

    test("A left click changes only the estimate, including after New on an alt", function()
        for _, mode in ipairs({ "vendor", "expensive", "cheaper", "rebound", "lost", "alreadyOffered", "noSource", "twice" }) do
            local e, n, b = setup(false, nil, "Farm")
            n.Tracker.StartSession()
            local key = n.Tracker.ItemKey(link)
            if mode == "expensive" or mode == "cheaper" then
                e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end
            end
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "alreadyOffered" then
                e.FireEvent("MERCHANT_SHOW")
                eq(#n.BagActions.GetMerchantQueue(), 1)
                e.FireEvent("MERCHANT_CLOSED")
            end
            n.Tracker.ToggleForceVendorItem(key)
            eq(n.Tracker.GetStats().itemCopper, 8000, mode)
            if mode == "twice" then n.Tracker.ToggleForceVendorItem(key) end
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = setup(false, n.db, "Bank")
            if mode == "cheaper" then a.FireEvent("AUCTION_HOUSE_CLOSED") end
            if mode == "noSource" then a.Auctionator = nil; a.FireEvent("AUCTION_HOUSE_CLOSED") end
            eq(x.Tracker.GetStats().itemCopper, 8000, mode)
            x.Tracker.ResetSession(false)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = setup(false, x.db, "Farm", b)
            if mode == "rebound" then f.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 100000 end end
            if mode == "lost" or mode == "noSource" then f.Auctionator = nil end
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            local want = mode == "vendor" or mode == "cheaper" or mode == "alreadyOffered" or mode == "twice"
            eq(#y.BagActions.GetMerchantQueue(), want and 1 or 0, mode)
            eq(y.BagActions.SellBatch(), want and 1 or 0, mode)
            eq(y.Prices.IsVendorOverride(10002, key), false)
        end
    end)

    test("A queued sale keeps its exact rule when the other character loots the same variant after New", function()
        local e, n, b = loginWithBoots(true, "Bank")
        n.Tracker.StartSession()
        b[1] = gear()
        b[1].isBound = true
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local key = n.Tracker.ItemKey(link)
        eq(n.Tracker.ToggleVendorOverride(key, 10002), true)
        n.Tracker.ResetSession(true)
        assert(n.db.pendingVendor[n.CharKey()][b[1].guid].manual)
        e.FireEvent("PLAYER_LOGOUT")
        local a, x, ab = loginWithBoots(true, "Farm", n.db)
        for _, t in ipairs(a.state.timers) do if t.delay == 1 then t.cb() end end
        ab[1] = gear()
        ab[1].isBound = true
        receipt(a)
        a.FireEvent("BAG_UPDATE_DELAYED")
        a.FireEvent("PLAYER_LOGOUT")
        local f, y = loginWithBoots(true, "Bank", x.db, b)
        for _, t in ipairs(f.state.timers) do if t.delay == 1 then t.cb() end end
        f.FireEvent("MERCHANT_SHOW")
        local queue = y.BagActions.ScanMerchant()
        eq(#queue, 1)
        eq(queue[1].guid, b[1].guid)
        eq(queue[1].fromSession, false)
        eq(y.Prices.IsVendorOverride(10002, "item:10002:-20"), false)
        eq(y.Tracker.ToggleVendorOverride(key, 10002), false)
        eq(#y.BagActions.ScanMerchant(), 0)
    end)

    test("Uncached stackable drops stay in one row across characters", function()
        for _, mode in ipairs({ "late", "instant", "rare" }) do
            local e, n, b = setup(false, nil, "Farm")
            local cloth = "|cffffffff|Hitem:4338::::::::60:::::::::|h[Mageweave Cloth]|h|r"
            local meta = { id = 4338, name = "Mageweave Cloth", link = cloth, quality = 1, icon = 132892,
                sellPrice = 250, bindType = 0, classID = 7 }
            if mode == "rare" then meta.quality = 3 end
            n.Tracker.StartSession()
            if mode ~= "late" then
                e.C_Item.GetItemInfoInstant = function() return 4338, "Trade Goods", "", "", 132892, 7, 0 end
            end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(cloth, 5))
            eq(n.Tracker.GetStats().pendingCount, 5)
            b[1] = { itemID = 4338, stackCount = 5, hyperlink = cloth }
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.items[4338] = meta
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 4338, true)
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = setup(false, n.db, "Bank")
            a.state.items[4338] = meta
            a.FireEvent("CHAT_MSG_LOOT", a.LOOT_ITEM_SELF_MULTIPLE:format(cloth, 3))
            local items = x.Tracker.GetSortedItems()
            eq(#items, 1)
            eq(items[1].count, 8)
            eq(items[1].looter, nil)
            eq(items[1].key, x.Tracker.ItemKey(cloth))
        end
    end)

    test("A bank alt cannot lend or remove Enchanting on the farmer's drops", function()
        for _, mode in ipairs({ "new", "upgrade", "bagsFirst" }) do
            for _, farmer in ipairs({ true, false }) do
                local e, n, b = loginWithBoots(farmer, "Farm")
                local wanted = farmer and 47500 or 8000
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                n.Tracker.StartSession()
                b[1] = gear()
                b[1].isBound = true
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.state.now = e.state.now + 150
                eq(n.Tracker.GetRunState().copper, wanted)
                e.FireEvent("PLAYER_LOGOUT")
                local s, key = n.db.session, n.Tracker.ItemKey(link)
                if mode == "upgrade" then
                    s.looters, s.gearOwners, s.looterCount = nil, nil, nil
                    s.items[key].looter, s.items[key].canDisenchant = nil, nil
                end
                local a, x, ab = loginWithBoots(not farmer, "Bank", n.db)
                eq(x.Tracker.GetStats().gross, wanted)
                eq(x.db.session.autoPauseReason, "outside", "the farmer's dungeon session waits while the alt is out in the world")
                x.Tracker.StartSession()
                eq(x.Prices.Evaluate(link, 10002), 55500 - wanted, "a parked quote never leaks into local actions")
                for _, t in ipairs(a.state.timers) do if t.delay == 1 then t.cb() end end
                ab[1] = gear()
                ab[1].isBound = true
                a.state.now = a.state.now + 160
                if mode == "bagsFirst" then a.FireEvent("BAG_UPDATE_DELAYED") end
                receipt(a)
                a.FireEvent("BAG_UPDATE_DELAYED")
                a.FireEvent("AUCTION_HOUSE_CLOSED")
                eq(x.Tracker.GetStats().gross, 55500)
                eq(#x.Tracker.GetSortedItems(), 2)
                eq(#x.Disenchant.GetQueue(), farmer and 0 or 1)
                eq(#x.BagActions.ScanMerchant(), farmer and 1 or 0)
                a.FireEvent("PLAYER_LOGOUT")
                local f, y = loginWithBoots(farmer, "Farm", x.db, b)
                eq(#y.Tracker.GetRunHistory(), 0, "an initial outside reading still needs confirmation")
                f.FireEvent("LOADING_SCREEN_DISABLED")
                eq(y.Tracker.GetStats().gross, 55500)
                eq(y.Tracker.GetRunHistory()[1].copper, wanted)
                eq(#y.Disenchant.GetQueue(), farmer and 1 or 0)
                eq(#y.BagActions.ScanMerchant(), farmer and 0 or 1)
            end
        end
    end)

    test("A deferred price keeps the profession recorded before the alt swap and New", function()
        for _, farmer in ipairs({ true, false }) do
            for _, archive in ipairs({ true, false }) do
                local e, n = loginWithBoots(farmer, "Farm")
                local wanted = farmer and 47500 or 8000
                e.state.items[10002] = nil
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                n.Tracker.StartSession()
                receipt(e)
                e.state.now = e.state.now + 150
                e.state.inInstance, e.state.instanceType = false, "none"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                eq(n.Tracker.GetRunHistory()[1].pendingCount, 1)
                if archive then n.Tracker.ResetSession(false) end
                e.FireEvent("PLAYER_LOGOUT")
                local a, x = loginWithBoots(not farmer, "Bank", n.db)
                a.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
                eq(x.Tracker.GetRunHistory()[1].copper, wanted)
                eq(x.Tracker.GetRunHistory()[1].pendingCount, 0)
                eq(x.Tracker.GetStats().gross, archive and 0 or wanted)
                eq(x.Tracker.GetLifetimeStats().gross, wanted)
                eq(x.Prices.Evaluate(link, 10002), 55500 - wanted)
            end
        end
    end)

    test("A shared suffix rule stays exact on the alt's row and after a queued sale crosses New", function()
        local e, n, b = loginWithBoots(true, "Farm")
        n.Tracker.StartSession()
        b[1] = gear()
        b[1].isBound = true
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("PLAYER_LOGOUT")
        local a, x, ab = loginWithBoots(true, "Bank", n.db)
        for _, t in ipairs(a.state.timers) do if t.delay == 1 then t.cb() end end
        ab[1] = gear()
        ab[1].isBound = true
        receipt(a)
        a.FireEvent("BAG_UPDATE_DELAYED")
        local key, variant = x.Tracker.LootKey(link), x.Tracker.ItemKey(link)
        assert(key ~= variant)
        eq(#x.Disenchant.GetQueue(), 1)
        x.Tracker.ToggleForceVendorItem(key)
        eq(x.Tracker.GetStats().gross, 55500)
        eq(#x.BagActions.ScanMerchant(), 0, "a valuation is not a sale rule")
        x.Tracker.ToggleForceVendorItem(key)
        eq(x.Tracker.GetStats().gross, 95000)
        assert(x.Tracker.ToggleVendorOverride(key, 10002))
        eq(x.Prices.IsVendorOverride(10002, variant), true)
        eq(x.Prices.IsVendorOverride(10002, "item:10002:-20"), false)
        eq(x.Tracker.GetStats().gross, 16000)
        eq(#x.BagActions.ScanMerchant(), 1)
        x.Tracker.ResetSession(false)
        eq(x.db.pendingVendor[x.CharKey()][ab[1].guid].key, variant)
        eq(#x.BagActions.ScanMerchant(), 1)
        eq(x.Tracker.ToggleVendorOverride(variant, 10002), false)
        eq(#x.BagActions.ScanMerchant(), 0)
    end)

    test("Session loot follows its own GUID after sorting, before/after bag events, across reload but never across characters", function()
        for _, enchanter in ipairs({ true, false }) do
            local e, n, bag = setup(enchanter)
            bag[1] = gear(true)
            e.state.equipment[8] = gear(true)
            n.Tracker.StartSession()
            bag[3] = gear()
            if enchanter then e.FireEvent("BAG_UPDATE_DELAYED") end
            receipt(e)
            if not enchanter then e.FireEvent("BAG_UPDATE_DELAYED") end
            local scan = enchanter and n.Disenchant.GetQueue or n.BagActions.ScanMerchant
            eq(scan()[1].slot, 3)
            bag[1], bag[2], bag[4] = e.state.equipment[8], bag[1], bag[3]
            e.state.equipment[8], bag[3] = nil, nil
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, false)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#scan(), 1)
            eq(scan()[1].slot, 4)
            local _, alt = setup(enchanter, n.db, "Asecond", { gear(true) })
            eq(#alt.Disenchant.GetQueue(), 0)
            eq(#alt.BagActions.ScanMerchant(), 0)
            local reload, same = setup(enchanter, alt.db, nil, bag)
            eq((enchanter and same.Disenchant.GetQueue or same.BagActions.ScanMerchant)()[1].slot, 4)
            reload.state.equipment[8], bag[4] = bag[4], nil
            reload.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, true)
            bag[4], reload.state.equipment[8] = reload.state.equipment[8], nil
            reload.FireEvent("BAG_UPDATE_DELAYED")
            eq(#same.Disenchant.GetQueue(), 0)
            eq(#same.BagActions.ScanMerchant(), 0)
        end
    end)

    test("Unproven copies, missing identity, old saves and unmatched or expired loot cannot authorize gear", function()
        for _, mode in ipairs({ "ambiguous", "missing", "legacy", "expired", "bank" }) do
            local e, n, b = setup(true)
            n.Tracker.StartSession()
            receipt(e)
            if mode == "expired" then e.state.now = e.state.now + 5 end
            if mode == "bank" then e.FireEvent("BANKFRAME_OPENED") end
            b[1] = gear()
            if mode == "ambiguous" then b[2] = gear() end
            if mode == "missing" then b[1].guid = false end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "bank" then e.FireEvent("BANKFRAME_CLOSED") end
            if mode == "legacy" then
                n.db.session.lootGuids = nil
                n.db.pendingVendor[n.CharKey()] = { [n.Tracker.ItemKey(link, 10002)] = { count = 1 } }
                n = select(2, setup(true, n.db, nil, b))
            end
            eq(#n.Disenchant.GetQueue(), 0, mode)
            eq(#n.BagActions.ScanMerchant(), 0, mode)
        end
    end)

    test("PreClick disarms stale slots and context panels suppress dangerous actions", function()
        local e, n, bag, button = setup(true)
        n.Tracker.StartSession()
        bag[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        for _, events in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "TRADE_SHOW", "TRADE_CLOSED" },
            { "MAIL_SHOW", "MAIL_CLOSED" }, { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" } }) do
            e.FireEvent(events[1])
            eq(button:IsShown(), false, events[1])
            eq(button:GetAttribute("type1"), nil)
            e.FireEvent(events[2])
            eq(button:IsShown(), true, events[2])
        end
        local keep = bag[1]
        bag[1] = gear(true)
        button:Click()
        eq(#e.state.secureClicks, 0)
        eq(button:GetAttribute("target-slot1"), nil)
        bag[1] = keep
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.HUD.Refresh()
        button:Click("RightButton")
        eq(#n.BagActions.ScanMerchant(), 0, "Skip also blocks vendor sale")
        n.Tracker.ResetSession(false)
        eq(#n.BagActions.ScanMerchant(), 0, "No pending vendor entry after skip")
    end)

    test("Price-only clicks leave unpriced gear unselected", function()
        local e, n, b = setup(false)
        n.db.prices.priority = { "vendor" }
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        for _ = 1, 2 do
            eq(#n.BagActions.GetMerchantQueue(), 0)
            eq(e.HIVEFarmMerchantSellBtn.label:GetText(), n.L.MERCHANT_REVIEW_PRICE)
            n.Tracker.ToggleForceVendorItem(n.Tracker.ItemKey(link, 10002))
            eq(#e.state.soldItems, 0)
        end
    end)

    test("Price override and sell intent differ. Only confirmed vendor consumption retires the saved GUID", function()
        local e, n, b = setup(true)
        local key = n.Tracker.ItemKey(link, 10002)
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 1)
        e.FireEvent("MERCHANT_SHOW")
        n.Tracker.ToggleForceVendorItem(key)
        eq(#n.BagActions.GetMerchantQueue(), 0)
        n.Tracker.ToggleVendorOverride(key, 10002)
        eq(#n.Disenchant.GetQueue(), 0)
        eq(#n.BagActions.GetMerchantQueue(), 1)
        n.Tracker.ResetSession(false)
        local use = e.C_Container.UseContainerItem
        e.C_Container.UseContainerItem = function() end
        eq(n.BagActions.SellBatch(), 0, "silent failure")
        eq(#n.BagActions.GetMerchantQueue(), 1)
        e.C_Container.UseContainerItem = use
        local original = b[1]
        b[1] = gear(true)
        eq(n.BagActions.SellBatch(), 0, "substitution before click")
        b[2] = original
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.SellBatch(), 1)
        eq(e.state.soldItems[1].slot, 2)
        eq(next(n.db.pendingVendor[n.CharKey()]), nil)
    end)

    test("A delayed Zul'Farrak sale survives early unlocks and repeated unconfirmed clicks", function()
        local e, n, b = setup(false)
        n.Tracker.StartSession()
        -- Seven soulbound weapons, including two copies of The Chief's Enforcer.
        -- The offer shows 21g 18s. Copper is hidden, so use sample remainders.
        local ids = { 274654, 11086, 9639, 9478, 18082, 9477, 9477 }
        local prices = { 26950, 28050, 28050, 28050, 30650, 35040, 35040 }
        for i, id in ipairs(ids) do
            local l = ("|cnIQ3:|Hitem:%d::::::::60:::::::|h[Weapon]|h|r"):format(id)
            e.state.items[id] = { id = id, name = "Weapon", link = l, quality = 3,
                icon = 132535, sellPrice = prices[i], bindType = 1, classID = 2 }
            b[i] = { itemID = id, stackCount = 1, hyperlink = l, isBound = true }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(l))
        end
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        local btn, sell, from = e.HIVEFarmMerchantSellBtn, e.C_Container.UseContainerItem, #e.state.chat
        local calls = 0
        e.C_Container.UseContainerItem = function() calls = calls + 1 end
        for attempt = 1, 3 do
            eq(btn.count:GetText(), "7×")
            eq(btn.value:GetText(), "+21g 18s")
            local first = #e.state.timers + 1
            btn:Click()
            eq(calls, attempt * 7)
            for slot = 1, 7 do
                e.FireEvent("ITEM_LOCKED", 0, slot)
                e.FireEvent("ITEM_UNLOCKED", 0, slot)
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if attempt < 3 then
                for i = first, #e.state.timers do
                    local t = e.state.timers[i]
                    if t.delay == n.VendorReceipts.WINDOW then t.cb() end
                end
            end
        end
        eq(#e.state.chat, from, "an unlock or timeout cannot prove that nothing sold")
        eq(n.Tracker.GetStats().salesCopper, 0)
        btn:Click()
        eq(calls, 21, "still waiting for the bag change")
        for slot = 1, 7 do sell(0, slot) end
        e.FireEvent("PLAYER_MONEY")
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_UPDATE")
        eq(btn.value:GetText(), "7 sold")
        eq(n.Tracker.GetStats().salesCopper, 211830, "one payment across both sale observers")
        eq(#e.state.chat, from)
    end)

    test("Blocked merchant clicks explain the cause, unanswered clicks quietly restore the offer", function()
        local e, n, b = setup(true)
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        n.Tracker.ToggleVendorOverride(n.Tracker.ItemKey(link, 10002), 10002)
        local btn, L = e.HIVEFarmMerchantSellBtn, n.L
        eq(#n.BagActions.GetMerchantQueue(), 1)
        local function click(reason)
            local from = #e.state.chat
            btn._scripts.OnMouseDown(btn)
            btn._scripts.OnClick(btn)
            local said = table.concat(e.state.chat, "\n", from + 1)
            if reason then
                eq(#e.state.chat, from + 1, reason)
                assert(said:find(L["MERCHANT_UNSOLD_" .. reason], 1, true), said)
            else
                assert(not said:find("sold", 1, true), said)
            end
        end
        e.state.cursorItem = {}
        click("CURSOR")
        e.state.cursorItem = nil
        e.FireEvent("MAIL_SHOW")
        click("WINDOW")
        e.FireEvent("MAIL_CLOSED")
        -- No lock, no payment, the stack just stays.
        local use = e.C_Container.UseContainerItem
        e.C_Container.UseContainerItem = function() end
        local timers = #e.state.timers
        click()
        assert(n.BagActions.GetPendingSales(), "waiting for the answer")
        local said = #e.state.chat
        for i = timers + 1, #e.state.timers do
            if e.state.timers[i].delay == n.VendorReceipts.WINDOW then e.state.timers[i].cb() end
        end
        eq(#e.state.chat, said)
        eq(#n.BagActions.GetMerchantQueue(), 1, "and the offer is back")
        e.C_Container.UseContainerItem = use
        click()
        eq(#e.state.soldItems, 1)
    end)

    test("One stack sold and one refused is no empty click", function()
        for _, how in ipairs({ "timeout", "unlock" }) do
            local e, n, b = setup(true)
            n.Tracker.StartSession()
            for slot = 1, 2 do
                b[slot] = gear()
                b[slot].guid = "Item-" .. slot
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            e.FireEvent("MERCHANT_SHOW")
            n.Tracker.ToggleVendorOverride(n.Tracker.ItemKey(link, 10002), 10002)
            eq(#n.BagActions.GetMerchantQueue(), 2, how)
            local use = e.C_Container.UseContainerItem
            e.C_Container.UseContainerItem = function(bag, slot) if slot == 1 then use(bag, slot) end end
            local from, timers = #e.state.chat, #e.state.timers
            n.BagActions.SellBatch()
            e.FireEvent("BAG_UPDATE_DELAYED")
            if how == "unlock" then
                e.FireEvent("ITEM_LOCKED", 0, 2)
                e.FireEvent("ITEM_UNLOCKED", 0, 2)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            for i = timers + 1, #e.state.timers do e.state.timers[i].cb() end
            eq(#e.state.soldItems, 1, how)
            eq(n.BagActions.GetPendingSales(), nil, how)
            eq(#e.state.chat, from, how)
        end
    end)

    test("Disenchant requires consumption and success even in town, and ignores interrupted casts", function()
        for _, mode in ipairs({ "town", "bagFirst", "castFirst", "interrupted" }) do
            local e, n, b, button = setup(true)
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "town" then e.state.resting = true; e.FireEvent("PLAYER_ENTERING_WORLD") end
            button:Click()
            eq(e.state.secureClicks[1].spell, 13262)
            if mode == "interrupted" then e.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "cast", 13262) end
            if mode ~= "bagFirst" then e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262) end
            eq(n.Tracker.GetStats().itemCopper, 8000, "No consumption yet")
            b[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "bagFirst" then e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262) end
            eq(n.Tracker.GetStats().itemCopper, mode == "interrupted" and 8000 or 0, mode)
        end
    end)

    test("A second disenchant click cannot displace the first cast or its material", function()
        local shard = "|cff0070dd|Hitem:14344::::::::60:::::::|h[Large Brilliant Shard]|h|r"
        for _, when in ipairs({ "pre", "bagFirst", "successFirst", "otherFailure", "otherSuccess", "otherStart",
            "lateFailure", "lateSuccess", "quiet", "interrupted", "expired", "material", "twice", "secret", "unknown" }) do
            local e, n, b, btn = setup(true)
            n.db.prices.bopUseDisenchant = false
            local meta = e.state.items[10002]
            meta.bindType, meta.quality, meta.itemLevel = 1, 3, 60
            e.state.items[14344] = { id = 14344, link = shard, name = "Large Brilliant Shard",
                quality = 3, icon = 132892, sellPrice = 5000, classID = 7, bindType = 0 }
            n.Tracker.StartSession()
            for i = 1, 2 do
                b[i] = gear(); b[i].isBound = true
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            e.state.resting = true
            e.FireEvent("PLAYER_ENTERING_WORLD")
            eq(n.Tracker.GetStats().itemCopper, 16000, when)
            local function cast(ev, guid)
                if ev == "SENT" then e.FireEvent("UNIT_SPELLCAST_SENT", "player", "Boots", guid, 13262)
                else e.FireEvent("UNIT_SPELLCAST_" .. ev, "player", guid, 13262) end
            end
            btn:Click()
            local count, guid = 1, "First"
            local slot = e.state.secureClicks[1].slot
            if when ~= "unknown" then
                if when ~= "otherFailure" then cast("SENT", guid) end
                if when ~= "otherSuccess" then cast("START", guid) end
            end
            if when == "quiet" or when == "interrupted" or when == "expired" then
                if when == "expired" then e.state.now = e.state.now + 7
                elseif when == "quiet" then cast("FAILED_QUIET", guid)
                else cast("INTERRUPTED", guid) end
                btn:Click()
                count, guid = 2, "Retry"
                eq(#e.state.secureClicks, count, when .. " allowed retry")
                cast("SENT", guid)
                cast("FAILED", "First")
            end
            if when == "pre" then btn:Click() end
            if when == "otherFailure" then cast("FAILED", "Other") end
            if when == "otherSuccess" then cast("SUCCEEDED", "Other") end
            if when == "otherStart" then cast("START", "Other"); cast("INTERRUPTED", "Other") end
            if when == "secret" then e.state.secretValues.Other = true; cast("FAILED", "Other") end
            if when == "successFirst" or when == "lateFailure" then cast("SUCCEEDED", guid) end
            if when == "lateFailure" then cast("FAILED", guid) end
            if when == "successFirst" then btn:Click() end
            b[slot] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            if when == "otherSuccess" then eq(n.Tracker.GetStats().itemCopper, 16000, when .. " foreign success") end
            if when == "bagFirst" then btn:Click() end
            if when ~= "successFirst" and when ~= "lateFailure" then cast("SUCCEEDED", guid) end
            eq(n.Tracker.GetStats().itemCopper, 8000, when .. " consumption")
            if when == "material" then btn:Click() end
            eq(#e.state.secureClicks, count, when .. " secure click")
            b[3] = { itemID = 14344, stackCount = 1, hyperlink = shard }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(shard))
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().itemCopper, 13000, when .. " material")
            if when == "twice" or when == "lateSuccess" then
                btn:Click()
                eq(#e.state.secureClicks, 2, when .. " next")
                cast("SENT", "Next")
                b[3 - slot] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                if when == "lateSuccess" then
                    cast("SUCCEEDED", guid)
                    eq(n.Tracker.GetStats().itemCopper, 13000, when .. " old success")
                end
                cast("SUCCEEDED", "Next")
                eq(n.Tracker.GetStats().itemCopper, 5000, when .. " second")
            end
        end
    end)

    test("Unequipping a previously saved sale after New and reload never authorizes old gear", function()
        local e, n, b = setup(false)
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.ResetSession(false)
        eq(#n.BagActions.ScanMerchant(), 1)
        local f, m, bag = setup(false, n.db, nil, b)
        eq(#m.BagActions.ScanMerchant(), 1)
        f.state.equipment[8], bag[1] = bag[1], nil
        f.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, true)
        f.FireEvent("BAG_UPDATE_DELAYED")
        bag[1], f.state.equipment[8] = f.state.equipment[8], nil
        f.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, false)
        f.FireEvent("BAG_UPDATE_DELAYED")
        eq(#m.BagActions.ScanMerchant(), 0)
    end)

    test("Removing a loot row revokes its matching old copies and unmatched receipts", function()
        for _, enchanter in ipairs({ true, false }) do
            local e, n, b = setup(enchanter)
            n.Tracker.StartSession()
            local key = n.Tracker.ItemKey(link, 10002)
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            n.Tracker.RemoveItem(key)
            b[2] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local scan = enchanter and n.Disenchant.GetQueue or n.BagActions.ScanMerchant
            eq(#scan(), 1)
            eq(scan()[1].slot, 2)
            receipt(e)
            n.Tracker.RemoveItem(key)
            b[3] = gear()
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#scan(), 0)
        end
    end)

    test("A late price immediately updates disenchant and merchant eligibility", function()
        local e, n, b = setup(true)
        local meta = e.state.items[10002]
        e.state.items[10002] = nil
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.Disenchant.GetQueue(), 0)
        eq(#n.BagActions.GetMerchantQueue(), 0)
        e.state.items[10002] = meta
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
        eq(#n.Disenchant.GetQueue(), 1)
        eq(#n.BagActions.GetMerchantQueue(), 0)
    end)

    test("Revoking Always Vendor cancels sales deferred from a previous session", function()
        local e, n, b = setup(false)
        local key = n.Tracker.ItemKey(link, 10002)
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 5000000 end
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.BagActions.ScanMerchant(), 0)
        n.Tracker.ToggleVendorOverride(key, 10002)
        n.Tracker.ResetSession(true)
        eq(#n.BagActions.ScanMerchant(), 1)
        b[2] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.ToggleVendorOverride(key, 10002)
        eq(#n.BagActions.ScanMerchant(), 0)
        n.Tracker.ToggleVendorOverride(key, 10002)
        eq(#n.BagActions.ScanMerchant(), 1)
        eq(n.BagActions.ScanMerchant()[1].slot, 2)
    end)

    test("Pressed disenchant and merchant buttons cancel if the preview changes underneath them", function()
        for _, enchanter in ipairs({ true, false }) do
            local e, n, b, button = setup(enchanter)
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 3000 end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local bracers = "|cff1eff00|Hitem:50002::::::::60:::::::|h[Bracers]|h|r"
            e.state.items[50002] = { id = 50002, name = "Bracers", link = bracers, quality = 2,
                icon = 132535, sellPrice = 4000, bindType = 2, classID = 4 }
            b[2] = { itemID = 50002, stackCount = 1, isLocked = true, hyperlink = bracers }
            e.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. bracers .. ".")
            e.FireEvent("BAG_UPDATE_DELAYED")
            if not enchanter then
                e.FireEvent("MERCHANT_SHOW")
                button = e.HIVEFarmMerchantSellBtn
            end
            button._scripts.OnEnter(button)
            assert(table.concat(e.GameTooltip.lines):find("Boots", 1, true))
            button._scripts.OnMouseDown(button, "LeftButton")
            b[2].isLocked = false
            e.FireEvent("BAG_UPDATE_DELAYED")
            assert(table.concat(e.GameTooltip.lines):find("Bracers", 1, true), "hovered tooltip follows the new target")
            button:Click()
            eq(#e.state.secureClicks, 0)
            eq(#e.state.soldItems, 0)
        end
    end)

    test("A new auction quote vetoes sales after reload, after New and between preview and click", function()
        for _, mode in ipairs({ "reload", "new", "click", "new-click" }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.BagActions.ScanMerchant(), 1)
            if mode:find("new") then n.Tracker.ResetSession(false) end
            if mode == "reload" or mode == "new" then e, n = setup(false, n.db, nil, b) end
            if mode:find("click") then
                e.FireEvent("MERCHANT_SHOW")
                eq(#n.BagActions.GetMerchantQueue(), 1)
            end
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 5000000 end
            if not mode:find("click") then e.FireEvent("MERCHANT_SHOW") end
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, 0, mode)
            eq(#n.BagActions.ScanMerchant(), 0, mode)
        end
    end)

    test("A price change without a bag event disarms disenchant before the protected click", function()
        local e, n, b, button = setup(true)
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(button:GetAttribute("target-slot1"), 1)
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 5000000 end
        button:Click()
        eq(#e.state.secureClicks, 0)
        eq(button:GetAttribute("type1"), nil)
    end)

    test("Restoring a reduced stack to its original count cannot restore an old sale", function()
        local e, n, b = setup(false)
        local meta = e.state.items[10002]
        meta.classID, meta.subClassID, meta.quality = 15, 0, 1
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 5000 end
        n.Tracker.StartSession()
        b[1] = gear()
        b[1].stackCount = 2
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, 2))
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.ResetSession(false)
        eq(#n.BagActions.ScanMerchant(), 1)
        for _, count in ipairs({ 1, 2 }) do
            b[1].stackCount = count
            e.FireEvent("BAG_UPDATE_DELAYED")
        end
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        eq(n.BagActions.SellBatch(), 0)
        eq(#e.state.soldItems, 0)
    end)

    test("Disenchant debits the original copy even after changing dungeon, repeating a run or clearing stats", function()
        for _, mode in ipairs({ "different", "same", "cleared" }) do
            local e, n, b, button = setup(true)
            local t = n.Tracker
            t.StartSession()
            for slot = 1, 2 do
                local other = slot == 2 and mode == "different"
                e.state.inInstance, e.state.instanceType = true, "party"
                e.state.instanceID, e.state.instanceName = other and 329 or 349, other and "Stratholme" or "Maraudon"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                b[slot] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(t.GetRunState().copper, (slot == 2 and not other) and 16000 or 8000)
                eq(n.db.run.items[t.LootKey(link)], 1, "only this leg owns the second drop")
                if slot == 1 then
                    e.state.now = e.state.now + 180
                    e.state.inInstance, e.state.instanceType = false, "none"
                    e.state.instanceID, e.state.instanceName = 0, ""
                    e.FireEvent("ZONE_CHANGED_NEW_AREA")
                    if mode == "cleared" then t.ResetLifetime() end
                    e.state.now = e.state.now + 10
                end
            end
            eq(button:GetAttribute("target-slot1"), 1)
            eq(n.Disenchant.GetQueue()[1].guid, b[1].guid)
            button:Click()
            eq(#e.state.secureClicks, 1)
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262)
            b[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(t.GetRunState().copper, 8000, mode)
            eq(t.GetRunHistory()[1].copper, 8000, mode)
            local stats = t.GetLifetimeStats()
            eq(stats.total, 8000, mode)
            for _, z in ipairs(stats.zones) do
                eq(z.total, mode == "different" and z.name == "Maraudon" and 0 or 8000, z.name)
            end
        end
    end)

    test("Farming into a new reagent stack works in both event orders, including across reload", function()
        for _, order in ipairs({ "bag", "chat", "merchant" }) do
            local e, n, b = setup(false)
            local function materials(env)
                local m = env.state.items[10002]
                m.classID, m.quality = 7, 1
                env.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 5000 end
            end
            materials(e)
            e.state.bags[5] = { slots = 10, bagType = 1, items = b }
            e.state.bags[0].items = {}
            b[1] = gear()
            b[1].stackCount = 8
            n.Tracker.StartSession()
            local function add(slot, qty)
                if not b[slot] then b[slot] = gear(); b[slot].stackCount = 0 end
                b[slot].stackCount = b[slot].stackCount + qty
                if order == "bag" then e.FireEvent("BAG_UPDATE_DELAYED") end
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, qty))
                if order ~= "bag" and not (order == "merchant" and qty == 3) then e.FireEvent("BAG_UPDATE_DELAYED") end
            end
            add(1, 2) -- old stock mixed with farmed copies
            e.state.now = e.state.now + 5
            add(2, 4)
            add(2, 3) -- stack keeps its GUID
            e.FireEvent("MERCHANT_SHOW")
            local offer = n.BagActions.GetMerchantQueue()
            eq(#offer, 1, order)
            eq(offer[1].bag, 5)
            eq(offer[1].stackCount, 7)
            e.FireEvent("MERCHANT_CLOSED")
            n.Tracker.ResetSession(false)
            local f = setup(false, n.db, nil, b)
            materials(f)
            f.FireEvent("MERCHANT_SHOW")
            f.HIVEFarmMerchantSellBtn:Click()
            eq(#f.state.soldItems, 1)
            eq(f.state.soldItems[1].stackCount, 7)
            eq(b[1].stackCount, 10)
            eq(b[2], nil)
        end
    end)

    local function pricesPage(e, n)
        n.Window.Show("prices")
        for _, frame in ipairs(e.state.frames) do
            if frame.profitSeg then return frame end
        end
        error("missing shared profit control")
    end

    test("Profit presets show the first qualifying AH listing to the copper, with the current cut in both languages", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale, savedDB = { schema = 3, prices = { deMinMarginPct = "invalid" } } })
            eq(n.Prices.GetMinProfitPct(), 5)
            local page = pricesPage(e, n)
            local gross
            e.state.items[10002] = { id = 10002, name = "Cloth", link = link, quality = 1, sellPrice = 1000, bindType = 0, classID = 7 }
            e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return gross end } } }
            local thresholds = { 1054, 1105, 1263 }
            for _, cut in ipairs({ true, false }) do
                if not cut then page.tAH:Click() end
                eq(n.db.prices.deductAHCut, cut)
                for i, pct in ipairs({ 0, 5, 20 }) do
                    local button = page.profitSeg.buttons[i]
                    local required = 1000 + math.max(1, pct * 10)
                    local price = cut and thresholds[i] or required
                    button._scripts.OnEnter(button)
                    local tip = table.concat(e.GameTooltip.lines, " ")
                    assert(tip:find(n.L.OPT_MIN_PROFIT, 1, true))
                    local example = cut and n.L.OPT_MIN_PROFIT_CUT or n.L.OPT_MIN_PROFIT_NO_CUT
                    assert(tip:find(example:format(n.FormatGold(price)), 1, true), tip)
                    button._scripts.OnLeave(button)
                    button:Click()
                    eq(n.Prices.GetMinProfitPct(), pct)
                    gross = price - 1
                    eq(n.Prices.Evaluate(link, 10002, true), 1000, "one copper short at " .. pct)
                    eq(n.Prices.GetQuote(link, 10002).ahBelowMinimum, true)
                    gross = price
                    local net, src = n.Prices.Evaluate(link, 10002, true)
                    eq(src, "ATR")
                    eq(net, required)
                    eq(n.Prices.GetQuote(link, 10002).ahBelowMinimum, false)
                end
            end
            eq(n.db.hud.dropAlertGold, 20, "profit settings do not alter the alert")
        end
    end)

    test("Changing the shared margin reprices a live drop and the open merchant offer before a click", function()
        local e, n, b = setup(false, { schema = 3, prices = { deMinMarginPct = 10 } })
        local item = e.state.items[10002]
        item.sellPrice, item.classID, item.quality, item.bindType = 10000, 7, 1, 0
        local gross = 11368 -- 1g 08s net, above the old flat 5s cap
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return gross end
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local page = pricesPage(e, n)
        e.FireEvent("MERCHANT_SHOW")
        eq(n.Prices.GetMinProfitPct(), 10)
        eq(n.Tracker.GetStats().vendorCopper, 10000)
        eq(#n.BagActions.GetMerchantQueue(), 1)
        page.profitSeg.buttons[2]:Click()
        eq(n.Tracker.GetStats().ahEstCopper, 10800)
        eq(#n.BagActions.GetMerchantQueue(), 0)
        eq(n.BagActions.SellBatch(), 0)
        page.profitSeg.buttons[3]:Click()
        eq(#n.BagActions.GetMerchantQueue(), 1)
        gross = 12632 -- 1g 20s net, meets the 20% threshold
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 0, "new price wins over the visible offer")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        gross = 11368
        n.BagActions.RefreshMerchantButton()
        eq(n.BagActions.SellBatch(), 1)
        eq(#e.state.soldItems, 1)
    end)

    test("Auction and disenchant profit compare net payouts once, including a tie and a one-copper boundary", function()
        local e, n, b = setup(true)
        e.state.items[10002].sellPrice = 10000
        local auction, materials = 11000, 11052
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return auction end
        e.Auctionator.API.v1.GetDisenchantPriceByItemLink = function() return materials end
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local function check(ah, de, sell, alternative, expected)
            auction, materials = ah, de
            n.Prices.InvalidateCache()
            n.Emit("PRICES_UPDATED")
            eq(#n.BagActions.ScanMerchant(), sell, "vendor with " .. ah .. "/" .. de)
            local queue = n.Disenchant.GetQueue()
            eq(#queue, expected and 1 or 0, "disenchant with " .. ah .. "/" .. de)
            if expected then
                eq(queue[1].altValue, alternative)
                eq(queue[1].deValue, expected)
                eq(queue[1].gain, expected - alternative)
            end
        end
        check(11000, 11052, 1)               -- 4.50% AH, 4.99% materials
        check(11000, 11053, 0, 10000, 10500) -- vendor is the qualifying sale
        check(11053, 11052, 0)               -- net AH hits the threshold exactly
        check(12000, 12599, 0)               -- 1c short of a 5% improvement over net AH
        check(12000, 12600, 0, 11400, 11970)
        local page = pricesPage(e, n)
        page.tAH:Click()
        check(12000, 12600, 0, 12000, 12600)
        page.profitSeg.buttons[1]:Click()
        check(10000, 10000, 1)
        check(10001, 10001, 0)
        check(10001, 10002, 0, 10001, 10002)
    end)

    test("Losing an AH quote below the previous margin cannot authorize a sale after lowering it", function()
        local e, n, b = setup(false)
        local api = e.Auctionator.API.v1
        api.GetAuctionPriceByItemLink = function() return 8700 end -- 82s65c vs 80s vendor
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        api.GetAuctionPriceByItemLink = nil
        pricesPage(e, n).profitSeg.buttons[1]:Click()
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.SellBatch(), 0)
        api.GetAuctionPriceByItemLink = function() return 8000 end
        n.BagActions.RefreshMerchantButton()
        eq(n.BagActions.SellBatch(), 1)
    end)

    test("A lost disenchant quote stays protected after a margin change, New and reload", function()
        for _, reset in ipairs({ false, true }) do
            local e, n, b = setup(true, { schema = 3, prices = { deMinMarginPct = 10 } })
            local api = e.Auctionator.API.v1
            api.GetAuctionPriceByItemLink = function() return 8000 end
            api.GetDisenchantPriceByItemLink = function() return 9000 end -- 8550 net vs 8000
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 0)
            if reset then
                n.Tracker.ResetSession(false)
                e, n = setup(true, n.db, nil, b)
                api = e.Auctionator.API.v1
                api.GetAuctionPriceByItemLink = function() return 8000 end
            end
            api.GetDisenchantPriceByItemLink = nil
            pricesPage(e, n).profitSeg.buttons[2]:Click()
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), 0)
            api.GetDisenchantPriceByItemLink = function() return 9000 end
            n.BagActions.RefreshMerchantButton()
            eq(#n.BagActions.GetMerchantQueue(), 0)
            api.GetDisenchantPriceByItemLink = function() return 8000 end
            n.BagActions.RefreshMerchantButton()
            eq(n.BagActions.SellBatch(), 1, "a fresh low material price releases the exact item")
        end
    end)

    test("A disenchant estimate at loot time survives a missing price before the first bag update", function()
        local e, n, b = setup(true)
        e.state.items[10002].bindType = 1
        n.Tracker.StartSession()
        receipt(e)
        eq(n.Tracker.GetStats().ahEstCopper, 23750)
        e.Auctionator.API.v1.GetDisenchantPriceByItemLink = nil
        e.FireEvent("AUCTION_HOUSE_CLOSED")
        b[1] = gear()
        b[1].isBound = true
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.SellBatch(), 0)
        eq(#n.Disenchant.GetQueue(), 0)
    end)

    test("A quote seen while the bag is locked protects the item after that source disappears", function()
        local e, n, b, button = setup(true)
        local api = e.Auctionator.API.v1
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 1)
        b[1].isLocked = true
        api.GetAuctionPriceByItemLink = function() return 500000 end
        e.FireEvent("AUCTION_HOUSE_CLOSED")
        eq(n.Tracker.GetStats().ahEstCopper, 475000)
        api.GetAuctionPriceByItemLink = nil
        e.FireEvent("AUCTION_HOUSE_CLOSED")
        b[1].isLocked = false
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 0)
        button:Click()
        eq(#e.state.secureClicks, 0)
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.SellBatch(), 0)
    end)

    test("Incomplete or stale material prices cannot downgrade profitable disenchant loot into a sale", function()
        local e, n, b, button = setup(true)
        e.Auctionator = nil
        local values = { [10002] = 8000, [16204] = 5000, [16203] = 40000, [14344] = 5000 }
        local stale
        e.NaowhForever = { AuctionPrice = function(id)
            return values[id], e.state.now - (stale and id == 16203 and 3 * 86400 or 0)
        end, AuctionSuffixPrice = function(id, l) if l == link then return values[id], e.state.now end end }
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Disenchant.GetQueue()[1].deValue, 16981)
        stale = true
        button:Click()
        eq(#e.state.secureClicks, 0, "an old material price cannot arm disenchant")
        e.FireEvent("AUCTION_HOUSE_CLOSED")
        eq(#n.Disenchant.GetQueue(), 0)
        values[16203] = 5000
        e.FireEvent("MERCHANT_SHOW")
        eq(n.Prices.GetQuote(link, 10002).deValue, 7006)
        eq(n.BagActions.SellBatch(), 0)
        stale, values[16203] = false, nil
        n.BagActions.RefreshMerchantButton()
        eq(n.Prices.GetQuote(link, 10002).deValue, 5581)
        eq(n.BagActions.SellBatch(), 0)
        values[16203] = 5000
        n.BagActions.RefreshMerchantButton()
        eq(n.BagActions.SellBatch(), 1)
    end)

    test("Auctionator material age applies to its aggregate estimate and per-ID fallback before selling", function()
        for _, direct in ipairs({ true, false }) do
            local e, n, b = setup(true)
            local age = 0
            local api = e.Auctionator.API.v1
            api.GetAuctionPriceByItemLink = function() return 8000 end
            api.GetDisenchantPriceByItemLink = direct and function() return 7375 end or nil
            api.GetAuctionPriceByItemID = function() return 5000 end
            api.GetAuctionAgeByItemID = function(_, id)
                if id == 16203 then return age end
                return 0
            end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 1)
            age = 3
            eq(n.BagActions.SellBatch(), 0)
            age = nil
            n.BagActions.RefreshMerchantButton()
            eq(#n.BagActions.GetMerchantQueue(), 0)
            age = 0
            n.BagActions.RefreshMerchantButton()
            eq(n.BagActions.SellBatch(), 1)
        end
    end)

    test("Auctionator's extra crystal and weapon essence affect the safety of a direct disenchant price", function()
        local e, n, b, button = setup(true)
        local api = e.Auctionator.API.v1
        local oldID, gross = 20725, 25000
        api.GetAuctionPriceByItemLink = function() return 8000 end
        api.GetDisenchantPriceByItemLink = function() return gross end
        api.GetAuctionAgeByItemID = function(_, id) return id == oldID and 3 or 0 end
        e.state.items[10002].quality = 3
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(select(3, n.Prices.GetDisenchantValue(link, 10002)), "stale", "check the extra mat even without a metadata argument")
        eq(#n.Disenchant.GetQueue(), 0)
        oldID = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 1)
        oldID = 20725
        button:Click()
        eq(#e.state.secureClicks, 0)
        gross = 6000
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        oldID = nil
        n.BagActions.RefreshMerchantButton()
        eq(n.BagActions.SellBatch(), 1)
        oldID = 10939
        for _, level in ipairs({ 21, 25, 26, 30 }) do
            local meta = { classID = 2, quality = 2, itemLevel = level }
            eq(select(3, n.Prices.GetDisenchantValue(link, 10002, meta)), "stale")
            meta.classID = 4
            eq(select(3, n.Prices.GetDisenchantValue(link, 10002, meta)), nil)
        end
    end)

    test("Auctionator prices high-level Forever gear from Forever materials instead of expansion materials", function()
        local e, n = setup(true)
        local api = e.Auctionator.API.v1
        local direct = 0
        api.GetDisenchantPriceByItemLink = function() direct = direct + 1; return 100000 end
        api.GetAuctionPriceByItemLink = function() return 8000 end
        api.GetAuctionPriceByItemID = function(_, id) return ({ [14344] = 10000, [20725] = 50000 })[id] end
        api.GetAuctionAgeByItemID = function() return 0 end
        local meta = { classID = 4, quality = 3, itemLevel = 65 }
        eq(n.Prices.GetDisenchantValue(link, 10002, meta), 95000)
        meta.itemLevel = 66
        local value, source, status = n.Prices.GetDisenchantValue(link, 10002, meta)
        eq(direct, 1)
        eq(value, 9690)
        eq(source, "ATR-DE")
        eq(status, nil)
    end)

    test("A disenchant quote first seen on the bag event protects against a later price outage", function()
        for _, reset in ipairs({ false, true }) do
            local e, n, b = setup(true)
            local api = e.Auctionator.API.v1
            api.GetDisenchantPriceByItemLink = nil
            n.Tracker.StartSession()
            receipt(e)
            b[1] = gear()
            api.GetDisenchantPriceByItemLink = function() return 25000 end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Disenchant.GetQueue()[1].deValue, 23750)
            api.GetDisenchantPriceByItemLink = nil
            if reset then n.Tracker.ResetSession(false) end
            e.FireEvent("MERCHANT_SHOW")
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, 0)
        end
    end)

    test("A missing vendor price is not free gear, and rare tradeable gear needs a live AH quote to disenchant", function()
        for _, mode in ipairs({ "missingVendor", "rare" }) do
            local e, n, b, button = setup(true)
            local meta = e.state.items[10002]
            local api = e.Auctionator.API.v1
            if mode == "rare" then
                meta.quality = 3
                api.GetAuctionPriceByItemLink = nil
            else
                meta.sellPrice = nil
                api.GetAuctionPriceByItemLink = function() return 1 end
            end
            api.GetDisenchantPriceByItemLink = function() return mode == "rare" and 9000 or 100 end
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].quality = meta.quality
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.BagActions.ScanMerchant(), 0)
            eq(#n.Disenchant.GetQueue(), 0)
            button:Click()
            eq(#e.state.secureClicks, 0, mode)
            if mode == "rare" then
                api.GetAuctionPriceByItemLink = function() return 8000 end
            else
                meta.sellPrice = 0 -- an explicitly unsellable item can still have material value
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 1, mode)
            button:Click()
            eq(#e.state.secureClicks, 1)
        end
    end)

    test("Goldwright aggregate disenchant quotes cannot trigger an action with expired material prices", function()
        local e, n, b, button = setup(true)
        local stale, value = true, 25000
        -- Goldwright provides the material quote. A separate exact price
        -- for the intact random variant lets us isolate the material age.
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 8000 end
        e.Auctionator.API.v1.GetDisenchantPriceByItemLink = nil
        e.GoldwrightAPI = {
            GetPriceInfo = function(id)
                return { normal = 8000, time = e.state.now - (stale and id == 16203 and 3 * 86400 or 0) }
            end,
            GetPrice = function(_, kind) if kind == "disenchant" then return value end end,
        }
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 0)
        stale = false
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 1)
        stale = true
        button:Click()
        eq(#e.state.secureClicks, 0)
        value = 6000
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        stale = false
        n.BagActions.RefreshMerchantButton()
        eq(n.BagActions.SellBatch(), 1)
    end)

    test("Fresh AH price after the cut decides even for a rare BoE, never for a quest starter", function()
        local e, n, b = setup(false)
        e.state.items[10002].quality = 3
        local quote, age = 50000, 0
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return quote end
        e.Auctionator.API.v1.GetAuctionAgeByItemLink = function() return age end
        n.Tracker.StartSession()
        b[1], b[2] = gear(), gear()
        b[2].questInfo = { questID = 123, isQuestItem = false, isActive = false }
        receipt(e)
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        eq(e.HIVEFarmMerchantSellBtn.value:GetText(), "2 kept")
        quote = 8700 -- above 84s vendor cap before cut, 82s65c after
        n.db.prices.deductAHCut = false
        eq(#n.BagActions.ScanMerchant(), 0)
        n.db.prices.deductAHCut = true
        eq(#n.BagActions.ScanMerchant(), 1)
        age = 7
        eq(#n.BagActions.ScanMerchant(), 0)
        age = 0
        n.BagActions.RefreshMerchantButton()
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 1)
        eq(e.state.soldItems[1].slot, 1)
        eq(e.HIVEFarmMerchantSellBtn.label:GetText(), "1 kept")
        eq(e.HIVEFarmMerchantSellBtn.value:GetText(), "1 sold")
        e.HIVEFarmMerchantSellBtn._scripts.OnEnter(e.HIVEFarmMerchantSellBtn)
        assert(table.concat(e.GameTooltip.lines):find("Protected or skipped", 1, true))
    end)

    test("Cheapest stacks go first so the most valuable gear stays in buyback after a second click", function()
        local e, n, b = setup(false)
        n.Tracker.StartSession()
        for i = 1, 15 do
            local id = 34000 + i
            local l = link:gsub("10002", tostring(id))
            e.state.items[id] = { id = id, name = "Item", link = l, quality = i == 15 and 0 or 3,
                icon = 132535, sellPrice = 100 * (16 - i), bindType = 1, classID = 4 }
            b[i] = { itemID = id, stackCount = i == 15 and 20 or 1, hyperlink = l, isBound = true }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(l, b[i].stackCount))
        end
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        local q, value, size, batch = n.BagActions.GetMerchantQueue()
        eq(#q, 15)
        eq(size, 12)
        eq(q[1].slot, 15, "even an expensive stack of greys goes first")
        eq(q[2].slot, 14)
        eq(q[15].slot, 1)
        eq(value - batch, 4200)
        eq(n.BagActions.SellBatch(), 12)
        assert(b[1] and b[2] and b[3])
        eq(n.BagActions.SellBatch(), 3)
        for i = 1, 15 do eq(e.state.soldItems[i].slot, 16 - i) end
    end)

    test("Unrelated bag or unlock events do not release an outstanding sale or allow duplicate clicks", function()
        for _, when in ipairs({ "late", "other", "unreadable", "rejected", "timeout" }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            local calls, btn = 0, e.HIVEFarmMerchantSellBtn
            e.C_Container.UseContainerItem = function() calls = calls + 1 end
            btn:Click()
            if when == "unreadable" then
                local guid = b[1].guid
                b[1].guid = false
                e.FireEvent("BAG_UPDATE_DELAYED")
                b[1].guid = guid
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("ITEM_LOCKED", 0, 2)
            e.FireEvent("ITEM_UNLOCKED", 0, 2)
            for _, timer in ipairs(e.state.timers) do if timer.delay == 0 then timer.cb() end end
            eq(btn.value:GetText(), n.L.MERCHANT_CHECKING)
            btn:Click()
            eq(calls, 1, when)
            local entry = n.Tracker.GetSortedItems()[1]
            if when == "rejected" then
                b[1].isLocked = true
                e.FireEvent("ITEM_LOCKED", 0, 1)
                b[1].isLocked = false
                e.FireEvent("ITEM_UNLOCKED", 0, 1)
                for _, t in ipairs(e.state.timers) do if t.delay == 0 then t.cb() end end
                eq(btn._disabled, true, "an unlock alone cannot release the offer")
            end
            if when == "timeout" or when == "rejected" then
                for _, t in ipairs(e.state.timers) do if t.delay == n.VendorReceipts.WINDOW then t.cb() end end
            else
                if when == "other" then e.FireEvent("ITEM_UNLOCKED", 0, 1) end
                b[1] = nil
                e.state.money = e.state.money + 8000
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            eq(calls, 1, "no automatic retries")
            eq(entry.soldCount or 0, b[1] and 0 or 1, when)
            eq(btn._disabled, not b[1], when)
        end
    end)

    test("A delayed potion sale is never a drink after closing the merchant", function()
        local l = "|cffffffff|Hitem:13444::::::::60:::::::|h[Major Mana Potion]|h|r"
        for _, when in ipairs({ "slow", "grace", "unlock", "rejected", "same", "other",
            "soldBeforeClose", "location", "missingGuid", "multiple" }) do
            local e, n, b = setup(false)
            e.state.items[13444] = { id = 13444, name = "Major Mana Potion", link = l, quality = 1,
                sellPrice = 500, bindType = 0, classID = 0 }
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function(_, k) if k == l then return 300 end end
            n.db.prices.deductConsumables = true
            b[2] = { itemID = 13444, stackCount = 8, hyperlink = l, guid = "old" }
            n.Tracker.StartSession()
            b[1] = { itemID = 13444, stackCount = 5, hyperlink = l, guid = "new" }
            if when == "multiple" then b[3] = { itemID = 13444, stackCount = 2, hyperlink = l, guid = "more" } end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(l, when == "multiple" and 7 or 5))
            e.FireEvent("BAG_UPDATE_DELAYED")
            local entry = n.Tracker.GetSortedItems()[1]
            e.FireEvent("MERCHANT_SHOW")
            local calls = 0
            e.C_Container.UseContainerItem = function(_, slot)
                calls = calls + 1
                b[slot].isLocked = true
            end
            e.HIVEFarmMerchantSellBtn:Click()
            eq(calls, when == "multiple" and 2 or 1, when)
            e.FireEvent("ITEM_LOCKED", 0, 1)
            if when == "soldBeforeClose" then b[1] = nil; e.state.money = e.state.money + 2500 end
            if when == "missingGuid" then b[1].guid = false end
            e.FireEvent("MERCHANT_CLOSED")
            e.state.now = e.state.now + (when == "grace" and 1 or 2)
            if when ~= "grace" and when ~= "soldBeforeClose" then
                for _, t in ipairs(e.state.timers) do if t.delay == 1.5 then t.cb() end end
            end
            local drink = when == "same" or when == "soldBeforeClose" or when == "other" or when == "multiple"
            if drink then b[2].stackCount = 7 end
            if when == "other" then e.FireEvent("BAG_UPDATE_DELAYED") end
            if when == "rejected" then b[1].isLocked = false else b[1] = nil end
            if when ~= "rejected" and when ~= "soldBeforeClose" then e.state.money = e.state.money + 2500 end
            if when == "location" then
                local loc = e.C_Item.GetItemLocation
                e.C_Item.GetItemLocation = function() error("stale") end
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(n.Tracker.GetStats().consumableCopper, 0)
                e.C_Item.GetItemLocation = loc
            elseif when == "unlock" then
                e.FireEvent("ITEM_UNLOCKED", 0, 1)
                e.state.timers[#e.state.timers].cb()
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            b[3] = nil
            if when == "multiple" then e.state.money = e.state.money + 1000 end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(entry.soldCopper or 0, when == "rejected" and 0 or when == "multiple" and 3500 or 2500, when)
            eq(n.Tracker.GetStats().consumableCopper, drink and 500 or 0, when)
            e.state.now = e.state.now + 2
            b[2].stackCount = b[2].stackCount - 1
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, drink and 1000 or 500, when)
        end
    end)

    test("Merchant lag keeps only locked stacks pending, even after closing the merchant", function()
        for _, when in ipairs({ "late", "closed", "reject", "mixed", "moved", "transfer" }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            for i = 1, 3 do b[i] = gear(); receipt(e) end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            local entry, calls, btn = n.Tracker.GetSortedItems()[1], 0, e.HIVEFarmMerchantSellBtn
            e.C_Container.UseContainerItem = function(_, slot)
                calls = calls + 1
                if slot == 1 then b[slot] = nil; e.state.money = e.state.money + 8000 end
                if slot == 2 then b[slot].isLocked = true end
            end
            btn:Click()
            eq(entry.soldCount, 1)
            if when ~= "mixed" then e.FireEvent("ITEM_LOCKED", 0, 2) end
            if when == "closed" then e.FireEvent("MERCHANT_CLOSED") end
            e.state.now = e.state.now + 2
            for _, timer in ipairs(e.state.timers) do if timer.delay == 1.5 then timer.cb() end end
            if when ~= "closed" then
                eq(btn.value:GetText(), n.L.MERCHANT_CHECKING, when)
                btn:Click()
                eq(calls, 3)
            end
            if when == "transfer" then e.FireEvent("PLAYER_LEAVING_WORLD") end
            if when == "moved" then b[4] = b[2] end
            if when == "reject" then b[2].isLocked = false else b[2] = nil end
            if when ~= "reject" and when ~= "moved" and when ~= "transfer" then e.state.money = e.state.money + 8000 end
            e.FireEvent("ITEM_UNLOCKED", 0, 2)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            local sold = (when == "reject" or when == "moved" or when == "transfer") and 1 or 2
            if when == "moved" then eq(btn._disabled, false, "remaining items are still available") end
            eq(calls, 3, "never retry an unanswered sale")
            eq(entry.soldCount, sold, when)
            eq(entry.soldCopper, sold * 8000, when)
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 900000 end
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(n.Tracker.GetStats().gross, sold * 8000 + (3 - sold) * 855000, when)
        end
    end)

    test("A large sale waits for confirmation, retries only by click and never skips the next batch", function()
        local e, n, b = setup(false)
        n.Tracker.StartSession()
        for slot = 1, 16 do b[slot] = gear(); receipt(e) end
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        local button = e.HIVEFarmMerchantSellBtn
        eq(button.count:GetText(), "12/16")
        local sell, calls = e.C_Container.UseContainerItem, 0
        e.C_Container.UseContainerItem = function(_, slot)
            calls = calls + 1
            b[slot].isLocked = true
        end
        button:Click()
        eq(calls, 12)
        eq(button.value:GetText(), "Checking bags…")
        button:Click()
        eq(calls, 12, "do not submit the same offer twice")
        for slot = 1, 10 do b[slot] = nil end
        e.state.money = e.state.money + 80000
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(button.label:GetText(), "10 sold")
        for slot = 11, 12 do b[slot].isLocked = false end
        e.FireEvent("ITEM_UNLOCKED", 0, 11)
        e.FireEvent("ITEM_UNLOCKED", 0, 12)
        for _, timer in ipairs(e.state.timers) do if timer.delay == 0 then timer.cb() end end
        eq(button._disabled, true)
        for _, timer in ipairs(e.state.timers) do if timer.delay == n.VendorReceipts.WINDOW then timer.cb() end end
        eq(button.label:GetText(), n.L.MERCHANT_NEXT)
        eq(button.count:GetText(), "6×", "the two rejected slots return to the offer")
        eq(calls, 12)
        e.C_Container.UseContainerItem = sell
        button:Click()
        eq(button.value:GetText(), "16 sold")
        eq(#e.state.soldItems, 6)
        for _, timer in ipairs(e.state.timers) do if timer.delay == 1.5 then timer.cb() end end
        eq(button.value:GetText(), "16 sold", "stale timer is harmless")
        e.FireEvent("MERCHANT_CLOSED")
        e.FireEvent("MERCHANT_SHOW")
        eq(button.value:GetText(), "Nothing to sell")
    end)

    test("Merchant with 72/84 main slots and 4/10 reagent slots sells the entire eligible farm across both clicks", function()
        local e, n = boot({ enchanter = true, skipWorld = true, locale = "enUS" })
        local bags, market, materials, expected = {}, {}, {}, {}
        e.Auctionator = { API = { v1 = {
            GetAuctionPriceByItemLink = function(_, l) return market[l] end,
            GetDisenchantPriceByItemLink = function(_, l) return materials[l] end,
        } } }
        for bag = 0, 5 do
            bags[bag] = { slots = bag == 0 and 20 or bag == 5 and 10 or 16, bagType = bag == 5 and 1 or 0, items = {} }
        end
        e.state.bags = bags
        local function add(pos, class, quality, bind, ah, de, qty, status)
            local id = 64000 + pos
            local bag = pos <= 20 and 0 or math.ceil((pos - 20) / 16)
            local slot = pos - (bag == 0 and 0 or 20 + (bag - 1) * 16)
            local l = ("|cnIQ%d:|Hitem:%d::::::::60:::::::|h[Drop %d]|h|r"):format(quality, id, pos)
            local item = { itemID = id, stackCount = qty, hyperlink = l, isBound = bind == 1, quality = quality }
            e.state.items[id] = { id = id, name = "Drop " .. pos, quality = quality, link = l, classID = class,
                bindType = bind, sellPrice = 10000, icon = 132535 }
            market[l], materials[l] = ah, de
            bags[bag].items[slot] = item
            if status ~= "old" then
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(l, qty))
                if status == "sell" then expected[id] = qty end
            end
            return item
        end
        for pos = 1, 50 do add(pos, 4, 3, 1, nil, 5000, 1, "old") end
        local mixed = add(85, 7, 1, 0, 1000, nil, 12, "old")
        e.FireEvent("PLAYER_ENTERING_WORLD")
        n.Tracker.StartSession()
        for pos = 51, 62 do add(pos, 4, 3, 1, nil, 10500, 1, "sell") end
        for pos = 63, 66 do add(pos, 2, 2, 2, 10000, 9000, 1, "sell") end
        add(67, 4, 3, 2, 10600, 10000, 1, "sell")
        add(68, 0, 1, 0, 5000, nil, 2, "sell")
        add(69, 4, 2, 2, 25000, 5000, 1, "keep")
        add(70, 4, 3, 1, nil, 15000, 1, "keep")
        add(71, 4, 4, 1, nil, 3000, 1, "keep")
        add(72, 4, 2, 2, 8000, 7000, 1, "keep").questInfo = { isQuestItem = true }
        mixed.stackCount = 17
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(mixed.hyperlink, 5))
        add(86, 7, 1, 0, 5000, nil, 15, "sell")
        add(87, 7, 1, 0, 6000, nil, 3, "sell")
        add(88, 7, 1, 0, 77000, nil, 1, "keep")
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        local button = e.HIVEFarmMerchantSellBtn
        eq(button.count:GetText(), "12/20")
        button:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(button.count:GetText(), "8×")
        button:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(button.label:GetText(), "6 kept")
        eq(button.value:GetText(), "20 sold")
        for _, sold in ipairs(e.state.soldItems) do
            eq(sold.stackCount, expected[sold.itemID], "unexpected sale of " .. sold.itemID)
            expected[sold.itemID] = nil
        end
        eq(next(expected), nil, "every eligible stack sold once")
        eq(bags[5].items[1].stackCount, 17)
        eq(#n.BagActions.ScanMerchant(), 0)
    end)

    test("Sorting keeps exact full or partial merges of pure session stacks without inheriting unsafe copies", function()
        for _, mode in ipairs({ "full", "partial", "moved", "town", "old", "new", "replacement", "extra", "short",
            "cursor", "trade", "bank", "gap", "unreadable", "receipt", "loading", "lostQuote", "gear" }) do
            local e, n, b = setup(false)
            local meta = e.state.items[10002]
            if mode ~= "gear" then meta.classID, meta.quality, meta.bindType = 7, 1, 0 end
            if mode == "old" then b[3] = gear() end
            n.Tracker.StartSession()
            b[1], b[2] = gear(), gear()
            b[1].stackCount, b[2].stackCount = 8, 6
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, 14))
            e.FireEvent("BAG_UPDATE_DELAYED")
            local key = n.Tracker.ItemKey(link)
            eq(#n.BagActions.ScanMerchant(), 2, mode)
            if mode == "town" then n.Tracker.PauseSession("resting")
            elseif mode == "cursor" then e.state.cursorItem = b[2]
            elseif mode == "bank" then e.FireEvent("BANKFRAME_OPENED")
            elseif mode == "trade" then e.FireEvent("TRADE_SHOW")
            elseif mode == "gap" then
                local guid = b[2].guid
                b[2].guid = false
                e.FireEvent("BAG_UPDATE_DELAYED")
                b[2].guid = guid
            elseif mode == "unreadable" then
                b[3] = gear(); b[3].guid = false
            elseif mode == "receipt" then receipt(e)
            elseif mode == "loading" then e.FireEvent("PLAYER_LEAVING_WORLD")
            elseif mode == "lostQuote" then e.Auctionator = nil; n.Prices.InvalidateCache() end
            if mode == "replacement" then b[1] = gear() end
            local dest = b[1]
            local src = b[2]
            dest.stackCount, b[2] = 14, nil
            if mode == "partial" then
                dest.stackCount, b[2], src.stackCount = 12, src, 2
            elseif mode == "new" then
                dest.stackCount, b[2] = 13, gear()
            elseif mode == "extra" then dest.stackCount = 15
            elseif mode == "short" then dest.stackCount = 13
            elseif mode == "moved" then b[4], b[1] = dest, nil end
            if mode == "loading" then e.FireEvent("PLAYER_ENTERING_WORLD", false, false) end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "trade" then e.FireEvent("TRADE_CLOSED")
            elseif mode == "bank" then e.FireEvent("BANKFRAME_CLOSED") end
            e.state.cursorItem = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            local ok = mode == "full" or mode == "partial" or mode == "moved" or mode == "town"
            eq(n.LootIdentity.Owns(dest.guid, key, dest.stackCount), ok or mode == "lostQuote", mode)
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), ok and (mode == "partial" and 2 or 1) or 0, mode)
            if ok then eq(n.Tracker.GetSortedItems()[1].soldCount, 14, mode) end
        end
    end)

    test("A mixed deposit consumes its own receipt and never authorizes a subsequent split", function()
        for _, order in ipairs({ "bag", "chat", "same" }) do
            local e, n, b = setup(false)
            b[1], b[2] = gear(), gear()
            b[1].stackCount, b[2].stackCount = 8, 6
            n.Tracker.StartSession()
            b[1].stackCount = 10
            if order == "bag" then e.FireEvent("BAG_UPDATE_DELAYED") end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, 2))
            if order == "chat" then e.FireEvent("BAG_UPDATE_DELAYED") end
            b[2].stackCount = 4
            b[3] = gear()
            b[3].stackCount = 2
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.BagActions.ScanMerchant(), 0, order)
            b[4] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, 1)
            eq(e.state.soldItems[1].slot, 4)
        end
    end)

    test("Closing mail, trade or bank records late withdrawals before accepting the next receipt", function()
        for _, events in ipairs({ { "MAIL_SHOW", "MAIL_CLOSED" }, { "TRADE_SHOW", "TRADE_CLOSED" },
            { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" } }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            e.FireEvent(events[1])
            b[1] = gear()
            e.FireEvent(events[2])
            e.FireEvent("BAG_UPDATE_DELAYED")
            b[2] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, 1)
            eq(e.state.soldItems[1].slot, 2, events[1])
        end
    end)

    test("An AH or disenchant outage cannot silently turn previously valuable farm gear into vendor loot", function()
        for _, mode in ipairs({ "auction", "disenchant", "auction-DE" }) do
            local e, n, b = setup(mode ~= "auction")
            local api = e.Auctionator.API.v1
            if mode ~= "disenchant" then api.GetAuctionPriceByItemLink = function() return 5000000 end end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), mode == "disenchant" and 1 or 0, mode)
            e.FireEvent("AUCTION_HOUSE_SHOW")
            if mode == "disenchant" then api.GetDisenchantPriceByItemLink = nil else api.GetAuctionPriceByItemLink = nil end
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(#n.Disenchant.GetQueue(), 0, mode)
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), 0, mode)
            eq(#e.state.soldItems, 0)
            api.GetAuctionPriceByItemLink = function() return 2000 end
            api.GetDisenchantPriceByItemLink = function() return 3000 end
            n.BagActions.RefreshMerchantButton()
            eq(n.BagActions.SellBatch(), 1, "actual low quotes permit sale again")
        end
    end)

    test("Quest starters can neither be disenchanted nor deleted after a delayed quest flag", function()
        local e, n, b, btn = setup(true)
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 1)
        b[1].questInfo = { isQuestItem = true, questID = 5678, isActive = true }
        btn:Click()
        eq(#e.state.secureClicks, 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 0)
        e.state.items[10002].quality = 0
        e.state.bags[0].slots = 2
        eq(n.BagActions.ScanJunk(), nil)
        eq(#n.BagActions.ScanMerchant(), 0)
    end)

    test("Late metadata refreshes grey loot without a session and independent unlocks count every sale", function()
        local e, n, b = setup(false)
        local m = e.state.items[10002]
        e.state.items[10002] = nil
        b[1], b[2] = gear(), gear()
        b[1].quality, b[2].quality = 0, 0
        e.FireEvent("MERCHANT_SHOW")
        local btn = e.HIVEFarmMerchantSellBtn
        eq(btn.value:GetText(), "Checking bags…")
        m.quality = 0
        e.state.items[10002] = m
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
        eq(btn.count:GetText(), "2×")
        e.C_Container.UseContainerItem = function(_, slot) b[slot].isLocked = true end
        btn:Click()
        for _, slot in ipairs({ 8, 1, 2 }) do
            b[slot] = nil
            if slot <= 2 then e.state.money = e.state.money + m.sellPrice end
            e.FireEvent("ITEM_UNLOCKED", 0, slot)
            local cb = e.state.timers[#e.state.timers]
            eq(cb.delay, 0)
            cb.cb()
            if slot ~= 2 then eq(btn.value:GetText(), "Checking bags…") end
        end
        eq(btn.value:GetText(), "2 sold")
        eq(#n.BagActions.GetMerchantQueue(), 0)
    end)

    test("Junk confirmation expires and never transfers to another stack, position or HUD style", function()
        local e, n, b = setup(false)
        e.state.items[10002].quality = 0
        e.state.bags[0].slots = 3
        b[1] = gear()
        e.FireEvent("BAG_UPDATE_DELAYED")
        local junk = n.HUD.GetJunkButton()
        junk:Click()
        eq(junk.label:GetText(), junk._junk.stackCount .. "× " .. junk._junk.name)
        eq(junk.valFs:GetText(), n.L.JUNK_CONFIRM)
        b[1] = gear()
        e.FireEvent("BAG_UPDATE_DELAYED")
        junk:Click()
        eq(#e.state.deletedItems, 0)
        b[2], b[1] = b[1], nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        junk:Click()
        eq(#e.state.deletedItems, 0)
        n.HUD.SwapMode()
        n.HUD.SwapMode()
        junk:Click()
        eq(#e.state.deletedItems, 0)
        e.state.now = e.state.now + 5
        junk:Click()
        eq(#e.state.deletedItems, 0)
        junk:Click()
        eq(#e.state.deletedItems, 1)
        eq(e.state.deletedItems[1].slot, 2)
    end)

    test("Discarding verified grey loot during a town pause leaves old copies out of the totals", function()
        local e, n, b = setup(false)
        e.state.items[10002].quality = 0
        b[1] = gear()
        n.Tracker.StartSession()
        b[2] = gear()
        e.state.bags[0].slots = 2
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.state.resting = true
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        eq(n.db.session.autoPauseReason, "resting")
        for i = 1, 2 do
            local act = n.BagActions.GetHudAction()
            eq(act.kind, "junk")
            eq(n.BagActions.DropJunk(act.item), true)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().itemCopper, i == 1 and 8000 or 0)
            eq(n.db.session.running, false)
        end
    end)

    test("Opening and dropping account for consumed session items once, never for a moved stack or unrelated gray junk", function()
        local e, n, b, button = setup(false)
        e.state.items[10002].classID, e.state.items[10002].quality = 15, 1
        n.Tracker.StartSession()
        b[1] = gear()
        b[1].hasLoot = true
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        eq(button:IsShown(), false)
        e.FireEvent("MERCHANT_CLOSED")
        button:Click()
        eq(e.state.secureClicks[1].macro, "/use 0 1")
        e.FireEvent("LOOT_OPENED", true, true)
        b[2], b[1] = b[1], nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Tracker.GetStats().itemCopper, 8000)
        b[2] = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Tracker.GetStats().itemCopper, 0)
        e.state.items[10002].quality = 0
        n.Prices.InvalidateCache()
        b[1] = gear()
        n.Tracker.ResetSession(true)
        b[2] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.DropJunk(n.BagActions.ScanJunk()), true)
        eq(n.Tracker.GetStats().itemCopper, 8000, "pre-existing gray")
        eq(n.BagActions.DropJunk(n.BagActions.ScanJunk()), true)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Tracker.GetStats().itemCopper, 0, "session gray deleted")
    end)

    test("Slow sales affect GPH only, never the alternative used by Sell or Disenchant", function()
        for _, quality in ipairs({ 2, 3 }) do
            for _, enchanter in ipairs({ false, true }) do
                local e, n, b, button = setup(enchanter)
                e.state.items[10002].quality = quality
                e.Auctionator.API.v1.GetAuctionPriceByItemLink = nil
                local rate = 1
                e.TSM_API = { GetCustomPriceValue = function(src, id)
                    if id ~= "i:10002" then return end
                    if src == "DBRegionSaleRate" then return rate end
                    if src == "DBMinBuyout" then return 600000 end
                end }
                n.Tracker.StartSession()
                b[1] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(n.Tracker.GetStats().itemCopper, enchanter and 23750 or 8000)
                eq(#n.Disenchant.GetQueue(), 0)
                button:Click()
                eq(#e.state.secureClicks, 0)
                e.FireEvent("MERCHANT_SHOW")
                eq(n.BagActions.SellBatch(), 0)
                rate = 10
                e.FireEvent("AUCTION_HOUSE_CLOSED")
                eq(n.Tracker.GetStats().itemCopper, 570000)
                eq(n.BagActions.SellBatch(), 0)
            end
        end
    end)

    test("No scan for a green item is not a cheap scan, including when a provider throws", function()
        for _, mode in ipairs({ "missing", "error", "disabled", "belowVendor" }) do
            local e, n, b = setup(true)
            local api = e.Auctionator.API.v1
            api.GetAuctionPriceByItemLink = function()
                if mode == "error" then error("scan unavailable") end
                return nil
            end
            if mode == "disabled" then n.db.prices.enabled.auctionator = false end
            if mode == "belowVendor" then n.db.prices.priority = { "vendor", "auctionator" } end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 0, mode)
            e.state.enchanter = false
            e.FireEvent("SPELLS_CHANGED")
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), 0, mode)
            if mode == "missing" or mode == "error" then
                api.GetAuctionPriceByItemLink = function() return 8000 end
                n.BagActions.RefreshMerchantButton()
            else
                e.HIVEFarmMerchantSellBtn:Click()
                local p = e.HIVEFarmMerchantReview
                assert(p and not next(p.picks))
                p.rows[1]:Click()
                p.apply:Click()
            end
            eq(n.BagActions.SellBatch(), 1, mode)
        end
    end)

    test("Permanent rules never transfer to a different suffix, even across a reload or an old ID-only rule", function()
        local other = link:gsub("%-19:", "-20:")
        for _, legacy in ipairs({ true, false }) do
            local e, n, b = setup(false)
            local key = n.Tracker.ItemKey(link, 10002)
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 600000 end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if legacy then n.db.prices.vendorOverrides[10002] = true
            else n.Tracker.ToggleVendorOverride(key, 10002) end
            e.FireEvent("PLAYER_LOGOUT")
            local f, m = setup(false, n.db, nil, b)
            f.Auctionator = e.Auctionator
            finishLoad(f)
            b[2] = gear()
            b[2].hyperlink = other
            f.FireEvent("CHAT_MSG_LOOT", f.LOOT_ITEM_SELF:format(other))
            f.FireEvent("BAG_UPDATE_DELAYED")
            eq(m.Prices.GetQuote(other, 10002, true).saleValue, 570000)
            f.FireEvent("MERCHANT_SHOW")
            if legacy then
                eq(m.BagActions.SellBatch(), 0, "ID-only overrides are not consent for random suffixes")
                m.Tracker.ToggleVendorOverride(key, 10002)
            end
            eq(m.BagActions.SellBatch(), 1)
            eq(f.state.soldItems[1].slot, 1)
            assert(b[2] and b[2].hyperlink == other)
        end
    end)

    test("The loot list cannot assign a rule or remove another item after a price or order change", function()
        for _, mode in ipairs({ "override", "value", "remove", "session" }) do
            local e, n, b = setup(false)
            local nextTimer = 1
            local function flushZero()
                while nextTimer <= #e.state.timers do
                    local t = e.state.timers[nextTimer]
                    nextTimer = nextTimer + 1
                    if t.delay == 0 then t.cb() end
                end
            end
            n.Tracker.StartSession()
            n.Window.Show("session")
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            flushZero()
            local row
            for _, f in ipairs(e.state.frames) do
                if f.lootRows and f.slotRows then row = f.lootRows[1]; break end
            end
            eq(row._entry.id, 10002)
            local btn = mode == "remove" and "RightButton" or "LeftButton"
            e.state.shiftDown = mode == "override" or mode == "session"
            row._scripts.OnEnter(row)
            row._scripts.OnMouseDown(row, btn)
            if mode == "session" then
                n.Tracker.ResetSession(true)
                receipt(e)
                flushZero()
            else
                local other = link:gsub("10002", "10003")
                e.state.items[10003] = { id = 10003, name = "Bracers", link = other, quality = 2,
                    icon = 132535, sellPrice = 9000, bindType = 2, classID = 4 }
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(other))
                flushZero()
                eq(row._entry.id, 10003)
                assert(not e.GameTooltip:IsOwned(row) or table.concat(e.GameTooltip.lines):find(other, 1, true))
            end
            local entry = row._entry
            row:Click(btn)
            eq(next(n.db.prices.vendorOverrides), nil, mode)
            eq(next(n.db.prices.itemRules), nil, mode)
            eq(e.HIVEFarmItemPriceMenu and e.HIVEFarmItemPriceMenu:IsShown() or false, false, mode)
            eq(entry.forcedVendor, nil, mode)
            eq(n.db.session.items[entry.key], entry, mode)
        end
    end)

    test("Merchant unlock and late data restore a proven GUID but cannot approve a replacement", function()
        for _, event in ipairs({ "ITEM_UNLOCKED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED" }) do
            for _, before in ipairs({ true, false }) do
                for _, replace in ipairs({ true, false }) do
                    local e, n, b = zulFarrak(1)
                    if before then e.FireEvent("MERCHANT_SHOW") end
                    local guid = b[1].guid
                    b[1].guid = false
                    e.FireEvent("BAG_UPDATE_DELAYED")
                    if not before then e.FireEvent("MERCHANT_SHOW") end
                    eq(#n.BagActions.GetMerchantQueue(), 0)
                    b[1].guid = replace and "another" or guid
                    local timers = #e.state.timers
                    if event == "ITEM_UNLOCKED" then e.FireEvent(event, 0, 1)
                    else e.FireEvent(event, 10002, true) end
                    for i = timers + 1, #e.state.timers do
                        local timer = e.state.timers[i]
                        if timer.delay == 0 then timer.cb() end
                    end
                    eq(#n.BagActions.GetMerchantQueue(), replace and 0 or 1, event)
                    e.HIVEFarmMerchantSellBtn:Click()
                    eq(#e.state.soldItems, replace and 0 or 1)
                end
            end
        end
    end)

    test("A quality filter excludes value, never a proven clam or fresh merchant loot", function()
        for _, later in ipairs({ true, false }) do
            local e, n, b, btn = setup(false)
            n.db.prices.minQuality = 3
            b[1] = shell(e)
            n.Tracker.StartSession()
            b[2] = shell(e)
            local meta = e.state.items[7973]
            if later then e.state.items[7973] = nil end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if later then
                e.state.items[7973] = meta
                e.FireEvent("ITEM_DATA_LOAD_RESULT", 7973, true)
            end
            eq(#n.Tracker.GetSortedItems(), 0)
            eq(n.Tracker.GetStats().pendingCount, 0)
            eq(n.Tracker.GetStats().gross, 0)
            eq(n.BagActions.GetHudAction().item.slot, 2)
            btn:Click()
            eq(e.state.secureClicks[1].macro, "/use 0 2")
            b[2] = nil
            e.FireEvent("LOOT_OPENED", true, true)
            e.FireEvent("BAG_UPDATE_DELAYED")
            b[3] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 1)
            eq(n.BagActions.SellBatch(), 1)
            eq(e.state.soldItems[1].slot, 3)
            eq(n.LootIdentity.LootedCount(n.db.session.items[n.Tracker.ItemKey(link, 10002)]), 0)
            eq(n.Tracker.GetStats().gross, 0)
            eq(n.Tracker.GetLifetimeStats().gross, 0)
        end
    end)

    test("A burst of ten loot lines cannot rescan the entire inventory per line", function()
        local e, n, b = setup(true)
        e.state.bags[0].slots = 20
        for i = 1, 4 do e.state.bags[i] = { slots = 16, bagType = 0, items = {} } end
        n.Tracker.StartSession()
        local reads, get = 0, e.C_Container.GetContainerItemInfo
        e.C_Container.GetContainerItemInfo = function(...)
            reads = reads + 1
            return get(...)
        end
        for i = 1, 10 do b[i] = gear(); receipt(e) end
        eq(reads, 0, "no actionable data before first bag event")
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 10)
        assert(reads <= 84 * 4, "bag reads per burst: " .. reads)
    end)

    test("A verified clam can finish in town in both event orders without starting the clock or adopting unrelated loot", function()
        for _, when in ipairs({ "bag", "chat", "unrelated", "manual" }) do
            local e, n, b, btn = setup(false)
            n.db.hud.dropAlert = false
            n.Tracker.StartSession()
            b[1] = shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.now = e.state.now + 180
            e.state.resting = true
            e.FireEvent("PLAYER_ENTERING_WORLD")
            eq(n.db.session.autoPauseReason, "resting")
            if when == "manual" then n.Tracker.PauseSession() end
            if when ~= "unrelated" then btn:Click() end
            e.FireEvent("LOOT_READY", true)
            e.FireEvent("LOOT_OPENED", true, true)
            b[1], b[2] = nil, gear()
            if when == "bag" then e.FireEvent("BAG_UPDATE_DELAYED") end
            receipt(e)
            e.FireEvent("LOOT_CLOSED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            b[3] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.now = e.state.now + 80
            eq(n.db.session.running, false, when)
            eq(n.Tracker.GetElapsed(), 180, when)
            local followup = when == "chat" or when == "bag"
            eq(n.Tracker.GetStats().itemCopper, followup and 8000 or 46, when)
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), followup and 1 or 0, when)
            if followup then eq(e.state.soldItems[1].slot, 2) end
            assert(b[3])
        end
    end)

    test("Coins from a verified container follow the farm, never a new dungeon or a closed loot window", function()
        local box = "|cffffffff|Hitem:16885::::::::60:::::::|h[Heavy Junkbox]|h|r"
        for _, when in ipairs({ "same", "outside", "next", "town", "bagFirst", "manual", "expired",
            "closed", "bank", "new", "unrelated" }) do
            local e, n, b, btn = setup(false)
            e.state.items[16885] = { id = 16885, name = "Heavy Junkbox", link = box, quality = 1,
                sellPrice = 46, classID = 15, icon = 132596 }
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 230, "Blackrock Depths"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            n.Tracker.StartSession()
            b[1] = { itemID = 16885, stackCount = 1, hyperlink = box, hasLoot = true }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(box))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.now = e.state.now + 210
            local running = when == "next" or when == "same"
            if when ~= "same" then
                e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", not running and when ~= "outside"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            end
            if when == "next" then
                e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format("Blackrock Depths"))
                e.state.now = e.state.now + 11
                e.state.inInstance, e.state.instanceType = true, "party"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
            end
            if when ~= "unrelated" then
                btn:Click()
                eq(#e.state.secureClicks, 1, when)
            end
            e.FireEvent("LOOT_OPENED", true, true)
            if when == "manual" then n.Tracker.PauseSession()
            elseif when == "expired" then e.state.now = e.state.now + 31
            elseif when == "closed" then e.FireEvent("LOOT_CLOSED")
            elseif when == "bank" then e.FireEvent("BANKFRAME_OPENED")
            elseif when == "new" then n.Tracker.ResetSession(false)
            elseif when == "bagFirst" then b[1] = nil; e.FireEvent("BAG_UPDATE_DELAYED") end
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver, 3 Copper.")
            b[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("LOOT_CLOSED")
            local tracked = running or when == "outside" or when == "town" or when == "bagFirst"
            eq(n.db.session.rawCopper, tracked and 10203 or 0, when)
            eq(n.db.session.zoneRaw["inst:230"], tracked and 10203 or nil, when)
            eq(n.db.session.running, running, when)
            if tracked then eq(n.Tracker.GetStats().gross, 10203, when) end
            if when == "same" then
                eq(n.Tracker.GetRunState().copper, 10203)
            else
                eq(n.Tracker.GetRunHistory()[1].copper, 46, "keep the value at the exit")
                if when == "next" then
                    eq(n.db.run.hadActivity, false)
                    eq(n.Tracker.GetRunState().copper, 0)
                end
            end
            if when == "outside" then eq(n.Tracker.GetElapsed(), 210) end
            if when == "town" or when == "bagFirst" then
                eq(n.Tracker.GetElapsed(), 210)
                n.Tracker.ResetSession(false)
                eq(n.db.lifetime.zones["inst:230"].rawCopper, 10203)
            end
        end
    end)

    test("Manual bag loot counts in an active session without borrowing a dungeon or starting a run", function()
        local function check(dropFirst, sellDrop)
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local function loot(slot)
                b[slot] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            if dropFirst then loot(2) end
            e.FireEvent("LOOT_OPENED", true, true) -- opened directly from the bag
            e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver, 3 Copper.")
            loot(1)
            e.FireEvent("LOOT_CLOSED")
            local s = n.db.session
            eq(s.rawCopper, 203)
            eq(s.zoneRaw["inst:209"], nil)
            eq(n.db.run.hadActivity, dropFirst)
            eq(n.Tracker.GetRunState().copper, dropFirst and 8000 or 0)
            if not dropFirst then loot(2) end
            local key = n.Tracker.ItemKey(link)
            local entry = s.items[key]
            eq(entry.count, 2)
            eq(entry.zoneCounts["inst:209"], 1)
            local bag = assert(n.LootIdentity.Record(b[1].guid, key, 1))
            local dungeon = assert(n.LootIdentity.Record(b[2].guid, key, 1))
            eq(bag.zone, nil)
            eq(bag.run, nil)
            eq(dungeon.zone, "inst:209")
            local sold, used = sellDrop and dungeon or bag, sellDrop and bag or dungeon
            assert(n.Tracker.ConfirmSale({ origin = sold, key = key, entry = entry, stackCount = 1, unitPrice = 8000 }))
            n.Tracker.RefreshSales()
            eq(entry.soldByZone[sold.zone or "__none__"].count, 1)
            eq(entry.soldByZone[used.zone or "__none__"], nil)
            local soldRow = s.recent[(dropFirst == sellDrop) and 2 or 1]
            eq(soldRow.zone, sold.zone)
            eq(soldRow.soldCount, 1)
            n.Tracker.DecrementItem(key, 1, used)
            eq(entry.count, 1)
            eq(entry.zoneCounts["inst:209"], sellDrop and 1 or nil)
            eq(#s.recent, 1)
            eq(s.recent[1], soldRow)
            eq(n.Tracker.GetRunState().copper, sellDrop and 8000 or 0)
            local stats = n.Tracker.GetLifetimeStats()
            eq(stats.gross, 8203)
            eq(#stats.zones, sellDrop and 1 or 0)
            if sellDrop then eq(stats.zones[1].total, 8000) end
            n.Tracker.ResetLifetime()
            eq(s.statsTrim.zoneItems[key][sold.zone or "__none__"], 1)
            eq(n.Tracker.GetLifetimeStats().gross, 0)
            n.Tracker.ResetSession(false)
            eq(n.Tracker.GetLifetimeStats().gross, 0)
        end
        for _, first in ipairs({ true, false }) do
            check(first, true)
            check(first, false)
        end
    end)

    test("Keep an open clam's receipt through manual loot and a pause after its contents arrive", function()
        local function check(mode, town)
            local e, n, b, btn = setup(false)
            n.Tracker.StartSession()
            b[1] = shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if town then
                e.state.resting = true
                e.FireEvent("PLAYER_ENTERING_WORLD")
            end
            btn:Click()
            eq(#e.state.secureClicks, 1)
            b[1].isLocked = true
            e.FireEvent("LOOT_OPENED", mode == "auto" or mode == "early", true)
            if mode == "early" then e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver.") end
            e.state.now = e.state.now + (mode == "auto" and 12 or 65)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "before" then n.Tracker.PauseSession() end
            if mode == "gear" then
                b[2] = gear()
                receipt(e)
            elseif mode ~= "early" then
                e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver.")
            end
            if mode == "after" or mode == "gear" then n.Tracker.PauseSession() end
            if mode == "afk" then n.Tracker.PauseSession("afk") end
            if mode == "next" then n.Tracker.ResetSession(false) end
            if mode == "moved" then b[3] = b[1] end
            if mode == "removed" then
                n.Tracker.RemoveItem(n.Tracker.ItemKey(clam))
                n.Tracker.StartSession()
                b[3] = shell(e)
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            end
            if mode == "bag" then b[1] = nil; e.FireEvent("BAG_UPDATE_DELAYED") end
            e.FireEvent("LOOT_CLOSED")
            e.state.now = e.state.now + 3
            b[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            local expected = mode == "next" and 0 or mode == "before" and 46 or mode == "gear" and 8000
                or (mode == "moved" or mode == "removed") and 246 or 200
            eq(n.Tracker.GetStats().gross, expected, mode)
            if town and mode ~= "removed" then eq(n.Tracker.GetElapsed(), 0, mode) end
        end
        for _, mode in ipairs({ "auto", "manual", "bag", "early", "before", "after", "gear", "afk",
            "moved", "removed", "next" }) do
            check(mode, false)
            check(mode, true)
        end
    end)

    test("Two quick HUD opens respect both consumption receipts when the first shell stays locked", function()
        for _, mode in ipairs({ "active", "resting", "reverse", "error", "next", "moved", "early" }) do
            local e, n, b, btn = setup(false)
            n.Tracker.StartSession()
            b[1], b[2] = shell(e), shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "resting" then
                e.state.resting = true
                e.FireEvent("PLAYER_ENTERING_WORLD")
            end
            eq(n.Tracker.GetStats().gross, 92, mode)
            local nextTimer = #e.state.timers + 1
            local function flushZero()
                while nextTimer <= #e.state.timers do
                    local t = e.state.timers[nextTimer]
                    nextTimer = nextTimer + 1
                    if t.delay == 0 then t.cb() end
                end
            end
            local function open(index)
                eq(n.BagActions.GetHudAction().item.slot, index)
                btn:Click()
                eq(#e.state.secureClicks, index)
                b[index].isLocked = true
                if mode == "early" and index == 1 then
                    e.FireEvent("BAG_UPDATE_DELAYED")
                    eq(n.BagActions.GetHudAction().item.slot, 2)
                    btn:Click()
                    eq(#e.state.secureClicks, 1)
                end
                e.FireEvent("LOOT_OPENED", true, true)
                e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver.")
                e.FireEvent("LOOT_CLOSED")
                e.FireEvent("BAG_UPDATE_DELAYED")
                flushZero()
            end
            open(1)
            open(2)
            if mode == "next" then n.Tracker.ResetSession(false) end
            if mode == "error" then e.FireEvent("UI_ERROR_MESSAGE", 0, e.ERR_CHEST_LOCKED or "Locked") end
            if mode == "moved" then b[4] = b[1] end
            b[mode == "reverse" and 2 or 1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            b[1], b[2] = nil, nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().gross, mode == "next" and 0 or mode == "moved" and 446 or 400, mode)
            eq(n.db.session.running, mode ~= "resting" and mode ~= "next")
        end
    end)

    test("A HUD click cannot credit a second item loot window to the first container", function()
        local e, n, b, btn = setup(false)
        n.Tracker.StartSession()
        b[1] = shell(e)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.state.resting = true
        e.FireEvent("PLAYER_ENTERING_WORLD")
        btn:Click()
        eq(#e.state.secureClicks, 1)
        e.FireEvent("LOOT_OPENED", true, true)
        e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver.")
        e.FireEvent("LOOT_CLOSED")
        -- The server has not yet confirmed consumption of the first clam.
        e.FireEvent("LOOT_OPENED", true, true)
        e.FireEvent("CHAT_MSG_MONEY", "You loot 5 Silver.")
        e.FireEvent("LOOT_CLOSED")
        b[1] = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.db.session.rawCopper, 200)
        eq(n.Tracker.GetStats().gross, 200)
        eq(n.db.session.running, false)
    end)

    test("Removing the last dungeon keeps unrelated bag loot in active and archived totals", function()
        for _, archived in ipairs({ false, true }) do
            local e, n = setup(false)
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local t = n.Tracker
            t.StartSession()
            receipt(e)
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.FireEvent("LOOT_OPENED", true, true)
            receipt(e)
            e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver, 3 Copper.")
            e.FireEvent("LOOT_CLOSED")
            e.state.now = e.state.now + 180
            if archived then t.ResetSession(false) end
            eq(t.GetLifetimeStats().gross, 26203)
            eq(t.RemoveLifetimeZone("inst:209"), true)
            eq(#t.GetLifetimeStats().zones, 0)
            eq(t.GetLifetimeStats().gross, 8203, archived and "archived" or "active")
            t.ResetSession(false)
            eq(t.GetLifetimeStats().gross, 8203)
            t.ResetLifetime()
            eq(t.GetLifetimeStats().gross, 0)
        end
    end)

    test("Manual and AFK pauses disarm both disenchant buttons and the HUD container action", function()
        for _, kind in ipairs({ "gear", "container" }) do
            local e, n, b, btn = setup(true)
            n.Tracker.StartSession()
            b[1] = kind == "gear" and gear() or shell(e)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(b[1].hyperlink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            n.Window.Show("session")
            local win = kind == "gear" and e.HIVEFarmWinDisenchantBtn
            for _, reason in ipairs({ "manual", "afk" }) do
                eq(btn:IsShown(), true)
                if win then eq(win:IsShown(), true) end
                if reason == "manual" then n.Tracker.PauseSession() else n.Tracker.PauseSession("afk") end
                eq(btn:IsShown(), false, kind)
                if win then eq(win:IsShown(), false); win:Click() end
                btn:Click()
                eq(#e.state.secureClicks, 0)
                eq(n.BagActions.GetHudAction(), nil)
                n.Tracker.StartSession()
            end
            eq(btn:IsShown(), true)
            if win then eq(win:IsShown(), true) end
        end
    end)

    test("A pause while the map is missing keeps the early loot and excludes the paused seconds", function()
        for _, when in ipairs({ "resume", "paused", "combat" }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 0, ""
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            b[1] = gear()
            receipt(e)
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.FireEvent("BAG_UPDATE_DELAYED")
            local first = e.state.now
            e.state.now = first + 3
            e.state.combat = when == "combat"
            n.Tracker.PauseSession()
            e.state.now = e.state.now + 30
            if when ~= "paused" then n.Tracker.StartSession() end
            e.state.now = e.state.now + 5
            e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local run = n.Tracker.GetRunState()
            eq(run.copper, 18000, when)
            eq(run.elapsed, when == "paused" and 3 or 8, when)
            eq(n.Lockouts.GetCurrentInstance().enteredAt, first)
            eq(n.db.session.items[n.Tracker.ItemKey(link)].zoneCounts["inst:209"], 1)
            if when == "paused" then n.Tracker.StartSession() end
            e.state.now = e.state.now + 60
            e.state.combat = false
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local r = n.Tracker.GetRunHistory()[1]
            eq(r.copper, 18000)
            eq(r.duration, when == "paused" and 63 or 68)
            eq(n.db.session.zoneElapsed["inst:209"], r.duration, when)
            eq(r.measured, when ~= "combat")
            eq(r.isNewPB, when ~= "combat")
        end
    end)

    test("An early drop and a pause after relog preserve the same seconds on the run and the spot", function()
        for _, mode in ipairs({ "relog", "reload", "new", "transfer" }) do
            for _, resume in ipairs({ true, false }) do
                local e, n = boot({ locale = "enUS", now = 1700000000 })
                n.Tracker.StartSession()
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
                e.state.now = e.state.now + 150
                if mode ~= "transfer" then
                    if mode == "reload" then e.C_UI.Reload() end
                    e.FireEvent("PLAYER_LOGOUT")
                    if mode == "new" then n.db.activeInstances[n.CharKey()].resetOffline = true end
                    e, n = boot({ locale = "enUS", now = e.state.now + 50, savedDB = n.db, skipWorld = true })
                end
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 0, ""
                if mode == "transfer" then e.FireEvent("ZONE_CHANGED_NEW_AREA")
                else e.FireEvent("PLAYER_ENTERING_WORLD", mode ~= "reload", mode == "reload") end
                e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
                e.state.now = e.state.now + 3
                n.Tracker.PauseSession()
                e.state.now = e.state.now + 20
                if resume then
                    n.Tracker.StartSession()
                    e.state.now = e.state.now + 5
                end
                e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                if not resume then n.Tracker.StartSession() end
                e.state.now = e.state.now + 70
                e.state.inInstance, e.state.instanceType = false, "none"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                local run = n.Tracker.GetRunHistory()[1]
                local active = resume and 228 or 223
                eq(n.Tracker.GetStats().elapsed, active, mode)
                eq(n.db.session.zoneElapsed["inst:209"], active, mode)
                eq(run.duration, mode == "new" and active - 150 or active, mode)
                eq(run.copper, mode == "new" and 10000 or 30000, mode)
                eq(run.measured, true, mode)
            end
        end
    end)

    test("Slow map at login counts early seconds once, with and without a pause", function()
        for _, delay in ipairs({ "nil", "secret", "error", "zero", "no event" }) do
            for _, mode in ipairs({ "pause", "resume", "running" }) do
                local e, n = boot({ locale = "enUS", now = 1700000000 })
                n.Tracker.StartSession()
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
                e.state.now = e.state.now + 150
                e.FireEvent("PLAYER_LOGOUT")
                e, n = boot({ locale = "enUS", now = e.state.now + 50, savedDB = n.db, skipWorld = true })
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
                local get = e.IsInInstance
                if delay == "zero" then e.state.instanceID = 0
                elseif delay == "secret" then e.state.secretValues.party = true
                elseif delay == "error" then e.IsInInstance = function() error("loading") end
                else e.IsInInstance = function() return nil, nil end end
                e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
                e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
                e.state.now = e.state.now + 5
                if mode ~= "running" then n.Tracker.PauseSession() end
                e.state.now = e.state.now + 5
                if mode == "resume" then n.Tracker.StartSession() end
                e.state.now = e.state.now + 5
                e.IsInInstance, e.state.secretValues.party, e.state.instanceID = get, nil, 209
                if delay == "no event" then n.Lockouts.ReconcileZone() else e.FireEvent("ZONE_CHANGED_NEW_AREA") end
                if mode == "pause" then n.Tracker.StartSession() end
                e.state.inInstance, e.state.instanceType = false, "none"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                local run = n.Tracker.GetRunHistory()[1]
                local wanted = mode == "pause" and 155 or mode == "resume" and 160 or 165
                local spot, elapsed = n.db.session.zoneElapsed["inst:209"], n.Tracker.GetStats().elapsed
                eq(run.duration, wanted, delay .. " " .. mode)
                eq(spot, wanted, delay .. " " .. mode)
                eq(elapsed, wanted, delay .. " " .. mode)
                eq(run.copper, 30000)
                eq(n.Tracker.PendingMapStart(), nil)
            end
        end
    end)

    test("A world farm keeps timing after a temporarily unreadable zone", function()
        local e, n = boot({ locale = "enUS", now = 1700000000 })
        n.Tracker.StartSession()
        e.state.now = e.state.now + 50
        local get = e.IsInInstance
        e.IsInInstance = function() return nil, nil end
        e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
        e.state.now = e.state.now + 10
        e.IsInInstance = get
        e.FireEvent("LOADING_SCREEN_DISABLED")
        e.state.now = e.state.now + 70
        e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
        n.Tracker.PauseSession()
        local s = n.db.session
        eq(s.zoneElapsed["world:Winterspring"], 130)
        eq(s.zoneRaw["world:Winterspring"], 30000)
        eq(n.db.run, nil)
    end)

    test("An early dungeon pull ends the reset alt's city pause before the map has loaded", function()
        for _, when in ipairs({ "gold", "combat", "loot", "afk", "pause" }) do
            local owner, alt = "Player-1-A5001", "Player-1-A5002"
            local e, n = boot({ playerGUID = owner, now = 1700000000, locale = "enUS" })
            e.state.inGroup = true
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
            e.state.now = e.state.now + 150
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = boot({ playerGUID = alt, now = e.state.now + 30, savedDB = n.db, locale = "enUS", skipWorld = true })
            a.state.resting, a.state.inGroup, a.state.isLeader = true, true, true
            a.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            eq(x.db.session.autoPauseReason, "resting")
            a.FireEvent("CHAT_MSG_SYSTEM", a.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
            eq(x.db.activeInstances[owner].resetOffline, true)
            if when == "pause" then x.Tracker.PauseSession() end
            a.FireEvent("PLAYER_LOGOUT")
            local f, m = boot({ playerGUID = owner, now = a.state.now + 29, savedDB = x.db, locale = "enUS", skipWorld = true })
            f.state.inInstance, f.state.instanceType, f.state.instanceID, f.state.instanceName = true, "party", 0, ""
            f.state.afk = when == "afk"
            f.state.items[10002] = { id = 10002, name = "Boots", link = link, quality = 2, icon = 132535,
                sellPrice = 8000, bindType = 2, classID = 4 }
            f.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            if when == "gold" then f.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            elseif when == "loot" then receipt(f)
            else f.FireEvent("PLAYER_REGEN_DISABLED") end
            f.state.now = f.state.now + 3
            f.state.instanceID, f.state.instanceName = 209, "Zul'Farrak"
            for _, t in ipairs(f.state.tickers) do t.cb() end
            local timed = when ~= "afk" and when ~= "pause"
            local r = m.Tracker.GetRunState()
            eq(r.elapsed, timed and 3 or 0, when)
            eq(r.measured, timed, when)
            eq(r.copper, when == "gold" and 10000 or when == "loot" and 8000 or 0, when)
            eq(m.Tracker.GetRunHistory()[1].copper, 20000)
        end
    end)

    test("Early loot waits for the real map without extending the bag match window or losing combat", function()
        for _, mode in ipairs({ "combat", "loot", "bagsFirst", "expired", "refused", "new", "outside", "pause" }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType = true, "party"
            e.state.instanceID, e.state.instanceName = 0, ""
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local s = n.db.session
            if mode == "combat" then
                e.FireEvent("PLAYER_REGEN_DISABLED")
            else
                if mode == "bagsFirst" then b[1] = gear(); e.FireEvent("BAG_UPDATE_DELAYED") end
                e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
                receipt(e)
                if mode ~= "bagsFirst" and mode ~= "expired" then b[1] = gear(); e.FireEvent("BAG_UPDATE_DELAYED") end
                eq(n.Tracker.GetStats().gross, 18000, "only the map is outstanding")
            end
            eq(s.zoneNames["inst:instance"], nil)
            eq(s.zoneNames["inst:0"], nil)
            eq(#n.Lockouts.GetSlots(), 0)
            if mode == "new" then n.Tracker.ResetSession(true)
            elseif mode == "refused" then e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            elseif mode == "outside" then
                e.state.inInstance, e.state.instanceType = false, "none"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                e.state.inInstance, e.state.instanceType = true, "party"
            elseif mode == "pause" then n.Tracker.PauseSession(); n.Tracker.StartSession() end
            e.state.now = e.state.now + 4
            e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
            e.FireEvent("LOADING_SCREEN_DISABLED")
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            if mode == "expired" then
                b[1] = gear()
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(#n.BagActions.ScanMerchant(), 0, "delayed map never refreshes old evidence")
            end
            local assigned = mode == "loot" or mode == "bagsFirst" or mode == "expired" or mode == "pause"
            eq(n.Tracker.GetRunState().copper, assigned and 18000 or 0, mode)
            eq(n.db.session.zoneRaw["inst:209"], assigned and 10000 or nil, mode)
            if mode == "loot" or mode == "bagsFirst" then
                local c = n.BagActions.ScanMerchant()[1]
                eq(n.LootIdentity.Origin(c).zone, "inst:209")
                eq(n.LootIdentity.Origin(c).run, n.db.run.lootSerial)
            end
            e.state.now = e.state.now + 116
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local h = n.Tracker.GetRunHistory()
            eq(#h, (assigned or mode == "combat") and 1 or 0, mode)
            if h[1] then
                eq(h[1].duration, 120)
                eq(h[1].copper, assigned and 18000 or 0)
                eq(h[1].instanceID, 209)
            end
            if mode == "refused" then eq(select(5, n.Lockouts.GetSlots()), true) end
        end
    end)

    test("Loot while a new map loads cannot inflate the previous run", function()
        for _, other in ipairs({ true, false }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType = true, "party"
            e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local serial = n.db.run.lootSerial
            e.state.now = e.state.now + 180
            e.state.instanceID, e.state.instanceName = 0, ""
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            b[2] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.state.now = e.state.now + 3
            e.state.instanceID, e.state.instanceName = other and 349 or 209, other and "Maraudon" or "Zul'Farrak"
            e.FireEvent("LOADING_SCREEN_DISABLED")
            local h = n.Tracker.GetRunHistory()
            eq(#h, other and 1 or 0)
            if other then
                eq(h[1].copper, 8000)
                eq(h[1].duration, 180)
            end
            eq(n.Tracker.GetRunState().copper, other and 18000 or 26000)
            eq(n.db.session.recent[2].run, serial)
            eq(n.db.session.recent[1].run, n.db.run.lootSerial)
            eq(n.db.run.lootSerial ~= serial, other)
            eq(#n.Lockouts.GetSlots(), other and 2 or 1)
        end
    end)

    test("Only a matching outstanding instance roll can follow the player to the city", function()
        for _, mode in ipairs({ "chat", "bag", "cancel", "different", "expired", "pushed", "manual", "bank", "closed", "none" }) do
            local e, n, b = setup(false)
            n.db.hud.dropAlert = false
            local meta = e.state.items[10002]
            meta.bindType, meta.quality = 1, 3
            e.state.inInstance, e.state.instanceType, e.state.instanceName, e.state.instanceID = true, "party", "Zul'Farrak", 209
            e.FireEvent("PLAYER_ENTERING_WORLD")
            n.Tracker.StartSession()
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 180
            e.GetLootRollItemLink = function() return mode == "different" and link:gsub("%-19:", "-20:") or link end
            if mode ~= "none" then e.FireEvent("START_LOOT_ROLL", 45, 60000) end
            if mode == "cancel" then e.FireEvent("CANCEL_LOOT_ROLL", 45) end
            if mode == "closed" then e.FireEvent("CANCEL_ALL_LOOT_ROLLS") end
            e.FireEvent("PLAYER_LEAVING_WORLD")
            e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", true
            e.FireEvent("PLAYER_ENTERING_WORLD")
            eq(n.db.session.autoPauseReason, "resting")
            if mode == "expired" then e.state.now = e.state.now + 130 end
            if mode == "manual" then n.Tracker.PauseSession() end
            if mode == "bank" then e.FireEvent("BANKFRAME_OPENED") end
            b[1] = gear()
            b[1].isBound = true
            if mode == "bag" then e.FireEvent("BAG_UPDATE_DELAYED") end
            if mode == "pushed" then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(link))
            else receipt(e) end
            if mode == "bank" then e.FireEvent("BANKFRAME_CLOSED") end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.now = e.state.now + 135
            eq(n.db.session.running, false)
            local won = mode == "bag" or mode == "chat"
            eq(n.Tracker.GetStats().itemCopper, won and 8000 or 0, mode)
            if won then
                local entry = n.db.session.items[n.Tracker.ItemKey(link, 10002)]
                eq(entry.zoneCounts["inst:209"], 1)
            end
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), won and 1 or 0, mode)
        end
    end)

    test("Verified stacks survive loading only with the original identity and full quantity", function()
        for _, pending in ipairs({ true, false }) do
            for _, mode in ipairs({ "empty", "guid", "bag", "bag-equipped", "more", "less", "merged", "different" }) do
                local e, n, b = setup(false)
                local m = e.state.items[10002]
                m.classID, m.quality = 7, 1
                e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 5000 end
                n.Tracker.StartSession()
                b[1] = gear()
                b[1].stackCount = 7
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, 7))
                e.FireEvent("BAG_UPDATE_DELAYED")
                if pending then n.Tracker.ResetSession(false) end
                e.FireEvent("PLAYER_LOGOUT")
                local f, nn = setup(false, n.db)
                f.Auctionator, f.state.items[10002] = e.Auctionator, m
                local guid = b[1].guid
                local bag = { slots = 10, bagType = 1, items = {} }
                if mode == "bag" or mode == "bag-equipped" then bag.slots = 0 end
                if mode == "bag-equipped" then
                    f.C_Container.ContainerIDToInventoryID = function(id) return 20 + id end
                    f.GetInventoryItemID = function(_, slot) if slot == 25 then return 123 end end
                end
                f.state.bags[5] = bag
                if mode == "guid" then bag.items = b; b[1].guid = false end
                finishLoad(f)
                f.FireEvent("BAG_UPDATE_DELAYED")
                f.FireEvent("MERCHANT_SHOW")
                eq(#nn.BagActions.GetMerchantQueue(), 0, mode)
                bag.slots, bag.items, b[1].guid = 10, b, mode == "different" and "other" or guid
                if mode == "merged" or mode == "more" then b[1].stackCount = 9 end
                if mode == "less" then b[1].stackCount = 5 end
                f.FireEvent("BAG_UPDATE_DELAYED")
                if mode == "merged" then b[1].stackCount = 7; f.FireEvent("BAG_UPDATE_DELAYED") end
                local good = mode == "empty" or mode == "guid" or mode == "bag" or mode == "bag-equipped"
                eq(nn.BagActions.SellBatch(), good and 1 or 0, mode .. " pending=" .. tostring(pending))
                if good then eq(f.state.soldItems[1].stackCount, 7) end
            end
        end
    end)

    test("A 0.9.7 run without an owner needs a unique matching realm visit, and always needs review", function()
        for _, mode in ipairs({ "verified", "ambiguous", "missing", "other", "late", "early", "wrongDungeon", "knownOld" }) do
            local at = 1700000200
            local key = "item:10002:-19"
            local owner = "Vexmage-ForeverEU"
            local visit = { name = "Zul'Farrak", instanceID = 209, enteredAt = at - 200,
                exitedAt = at, counted = true, inside = false, dirty = true }
            -- Fields stored by the released version, without 1.0 owner, receipt or review data.
            local db = {
                activeInstances = { [owner] = visit },
                runHistory = { { char = "Vexmage", at = at, key = "209", name = visit.name,
                    instanceID = 209, duration = 200, copper = 24000, isNewPB = true, pb = 200 } },
                session = { running = false, startedAt = at - 200, elapsed = 200, autoPauseReason = "resting",
                    items = { [key] = { key = key, id = 10002, link = link, name = "Boots", quality = 3,
                        unitValue = 8000, totalValue = 24000, count = 3, source = "VND", lastAt = at - 20,
                        zoneKey = "inst:209", zoneCounts = { ["inst:209"] = 3 } } } },
            }
            if mode == "ambiguous" then db.activeInstances["Vexmage-Another"] = visit end
            if mode == "missing" then db.activeInstances = {} end
            if mode == "other" then db.runHistory[1].char = "Other" end
            if mode == "late" then visit.enteredAt = at - 5 end
            if mode == "early" then visit.exitedAt = at - 80 end
            if mode == "wrongDungeon" then visit.instanceID = 329 end
            if mode == "knownOld" then db.session.carried = { [owner] = { first = true } } end
            local e, n = boot({ savedDB = db, skipWorld = true, locale = "enUS", now = at + 5 })
            local items = { gear(), gear(), gear() }
            for _, item in ipairs(items) do item.isBound = true end
            items[1].guid = "first"
            e.state.items[10002] = { id = 10002, name = "Boots", link = link, quality = 3,
                icon = 132535, sellPrice = 8000, bindType = 1, classID = 4 }
            e.state.resting = true
            e.state.bags[0] = { slots = 16, items = items }
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 0, mode)
            eq(n.BagActions.SellBatch(), 0)
            local button = e.HIVEFarmMerchantSellBtn
            button:Click()
            local panel = e.HIVEFarmMerchantReview
            if mode == "verified" or mode == "knownOld" then
                eq(#panel.items, mode == "verified" and 3 or 2)
                eq(next(panel.picks), nil)
                panel.rows[1]:Click()
                panel.apply:Click()
                eq(#e.state.soldItems, 0)
                button:Click()
                eq(#e.state.soldItems, 1)
                eq(e.state.soldItems[1].slot, mode == "verified" and 1 or 2)
            else
                eq(panel, nil, mode)
                eq(#e.state.soldItems, 0)
            end
        end
    end)

    test("A price for the base item cannot replace a missing random suffix at the vendor or in a disenchant", function()
        for _, ench in ipairs({ false, true }) do
            for _, mode in ipairs({ "id", "fallback", "noKey", "noExact", "error", "naowh", "tsm", "goldwright", "aux", "auctioneer" }) do
                local e, n, b, btn = setup(ench)
                local api, precise = e.Auctionator.API.v1, true
                api.GetAuctionPriceByItemLink = function()
                    if precise then return 600000 end
                    if mode == "fallback" or mode == "noKey" or mode == "noExact" or mode == "error" then return 3000 end
                end
                api.IsAuctionDataExactByItemLink = function()
                    if not precise and mode == "error" then error("price scan failed") end
                    return precise or mode == "noKey"
                end
                if mode == "id" then api.GetAuctionPriceByItemID = function() return 3000 end end
                if mode == "noKey" then
                    e.Auctionator.Utilities = { DBKeyFromLink = function(_, callback)
                        callback(precise and { "gr:10002:5", "10002" } or { "10002" })
                    end }
                end
                n.Tracker.StartSession()
                b[1] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(n.Prices.GetQuote(link, 10002).saleValue, 570000)
                precise = false
                local cheap = function() return 3000 end
                if mode == "noExact" then api.IsAuctionDataExactByItemLink = nil end
                if mode == "naowh" then e.NaowhForever = { AuctionPrice = cheap } end
                if mode == "tsm" then e.TSM_API = { GetCustomPriceValue = cheap } end
                if mode == "goldwright" then e.GoldwrightAPI = { GetPrice = cheap } end
                if mode == "aux" then e.aux = { history = { market_value = cheap } } end
                if mode == "auctioneer" then e.AucAdvanced = { API = { GetMarketValue = cheap } } end
                e.FireEvent("AUCTION_HOUSE_CLOSED")
                eq(#n.Disenchant.Scan(true), 0, mode)
                btn:Click()
                eq(#e.state.secureClicks, 0, mode)
                e.FireEvent("MERCHANT_SHOW")
                eq(n.BagActions.SellBatch(), 0, mode)
                eq(e.HIVEFarmMerchantSellBtn._review, false, "lost quote " .. mode)
                assert(b[1])
            end
        end
    end)

    test("An exact flag alone cannot certify unresolvable or expired variant prices", function()
        for _, fault in ipairs({ "missing helper", "expired", "no age", "throws" }) do
            for _, ench in ipairs({ false, true }) do
                local e, n, b = setup(ench)
                local api, cold = e.Auctionator.API.v1, false
                api.GetAuctionPriceByItemLink = function() return cold and 3000 or 600000 end
                api.GetAuctionAgeByItemID = function(_, id)
                    if cold and id == 10002 then
                        if fault == "throws" then error("source not ready") end
                        if fault == "no age" then return nil end
                        if fault == "expired" then return 3 end
                    end
                    return 0
                end
                n.Tracker.StartSession()
                b[1] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(n.Prices.GetQuote(link, 10002).hasQuote, true)
                cold = true
                if fault == "missing helper" then e.Auctionator.Utilities = nil end
                eq(#n.Disenchant.Scan(true), 0, fault)
                e.FireEvent("MERCHANT_SHOW")
                eq(n.BagActions.SellBatch(), 0, fault)
                eq(e.HIVEFarmMerchantSellBtn._review, false, fault)
                assert(b[1])
            end
        end
    end)

    test("Forever bonus lists keep sale rules, receipts and prices on their own variants", function()
        local eagle = "|cnIQ2:|Hitem:10002::::::::14:1485::1:1:12718:1:28:5239:::::|h[Boots of the Eagle]|h|r"
        local bear = eagle:gsub("12718", "12722"):gsub("Eagle", "Bear")
        local baseItem = eagle:gsub(":1:12718:", "::")
        for _, mode in ipairs({ "numeric", "rule", "receipt", "unresolved", "disenchant", "exact" }) do
            local e, n, b = setup(mode == "disenchant")
            local api = e.Auctionator.API.v1
            local exact = mode == "exact" or mode == "rule"
            api.GetAuctionPriceByItemLink = function(_, l)
                if mode == "rule" or mode == "numeric" then return 600000 end
                if l == eagle or l == bear then return 3000 end
            end
            -- Auctionator can return true and the base price when the item
            -- name is still loading. Its generated key reveals the fallback.
            api.IsAuctionDataExactByItemLink = function() return true end
            e.Auctionator.Utilities = { DBKeyFromLink = function(_, cb)
                cb(exact and { "gr:10002:5", "10002" } or { "10002" })
            end }
            local itemKey = n.Tracker.ItemKey
            local first, second = itemKey(eagle), itemKey(bear)
            assert(first ~= second and first ~= itemKey(baseItem), "bonus IDs are part of the key")
            eq(itemKey(baseItem), "item:10002:0", "context and modifiers are not random bonuses")
            eq(itemKey(eagle:gsub("14:1485", "60:1486"):gsub("5239","5255")), first)
            eq(itemKey(eagle:match("|H([^|]+)|h")), first)
            local combined = eagle:gsub("1:12718:", "2:12718:12688:")
            eq(itemKey(combined), itemKey(combined:gsub("12718:12688","12688:12718")))
            assert(itemKey(combined) ~= first)
            n.Tracker.StartSession()
            if mode == "numeric" then n.db.prices.vendorOverrides[10002] = true end
            b[1] = gear(); b[1].hyperlink = mode == "receipt" and bear or eagle
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(eagle))
            if mode == "rule" then
                n.Tracker.ToggleVendorOverride(first, 10002)
                eq(n.Prices.IsVendorOverride(10002, first), true)
                eq(n.Prices.IsVendorOverride(10002, second), false)
                b[2] = gear(); b[2].hyperlink = bear
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(bear))
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "receipt" then eq(n.LootIdentity.Owns(b[1].guid, first, 1), false) end
            eq(#n.Disenchant.Scan(true), 0, mode)
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), (mode == "exact" or mode == "rule") and 1 or 0, mode)
            if mode == "rule" then eq(e.state.soldItems[1].slot, 1); assert(b[2]) end
        end
    end)

    test("Fresh higher priority materials beat a lower direct quote only with the full yield priced", function()
        local e, n = setup(true)
        local m, api = e.state.items[10002], e.Auctionator.API.v1
        m.bindType, m.quality = 1, 3
        n.db.prices.priority = { "naowh", "auctionator", "vendor" }
        n.db.prices.deductAHCut = false
        local age = 5
        api.GetAuctionAgeByItemID = function() return age end
        e.NaowhForever = { AuctionPrice = function(id)
            if id == 14344 then return 60000, e.state.now end
        end }
        for _, days in ipairs({ 5, 0 }) do
            age = days
            local v, src, status = n.Prices.GetDisenchantValue(link, 10002)
            eq(v, 60000)
            eq(src, "NF-DE")
            eq(status, nil)
            eq(n.Prices.Evaluate(link, 10002, true), 60000)
        end
        m.quality = 2
        eq(n.Prices.GetDisenchantValue(link, 10002), 25000, "partial material prices do not win")
        m.quality = 3
        n.db.prices.enabled.naowh = false
        eq(n.Prices.GetDisenchantValue(link, 10002), 25000)
        n.db.prices.enabled.naowh = true
        n.db.prices.priority = { "auctionator", "naowh", "vendor" }
        eq(n.Prices.GetDisenchantValue(link, 10002), 25000)
    end)

    test("A stale suffix scan cannot cancel a higher priority estimate or authorize a sale", function()
        local e, n, b = setup(true)
        n.db.prices.priority = { "tsm", "auctionator", "vendor" }
        n.db.prices.deductAHCut = false
        local api, age = e.Auctionator.API.v1, 5
        api.GetAuctionAgeByItemID = function() return age end
        e.TSM_API = {
            ToItemString = function(l) if l == link then return "i:10002::-19" end end,
            GetCustomPriceValue = function(src, item)
                if item ~= "i:10002::-19" or src == "Destroy" then return end
                return src == "DBRegionSaleRate" and 15 or 400000
            end,
        }
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local q = n.Prices.GetQuote(link, 10002, true)
        eq(q.value, 400000)
        eq(q.source, "TSM")
        eq(q.hasQuote, false)
        eq(#n.Disenchant.GetQueue(), 0)
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.SellBatch(), 0)
        age = 0
        q = n.Prices.GetQuote(link, 10002, true)
        eq(q.hasQuote, true, "a fresh exact link is still preferred to a base estimate")
        eq(q.value, 8000)
    end)

    test("Only exact auction quotes can approve a variant, even before its first price", function()
        for _, mode in ipairs({ "ordinary", "auctionator", "naowh", "missing", "stale", "mixed" }) do
            local e, n, b = setup(false)
            local api = e.Auctionator.API.v1
            local item = mode == "ordinary" and link:gsub("%-19:", "0:") or link
            api.GetAuctionPriceByItemLink = function() return 3000 end
            api.IsAuctionDataExactByItemLink = function(_, l) return mode == "auctionator" and l == link end
            if mode == "naowh" or mode == "stale" or mode == "mixed" then
                e.NaowhForever = {
                    AuctionPrice = function() return 3000 end,
                    AuctionSuffixPrice = function(id, l)
                        if id == 10002 and l == link then
                            return mode == "mixed" and 600000 or 3000, e.state.now - (mode == "stale" and 864000 or 0)
                        end
                    end,
                }
            end
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].hyperlink = item
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(item))
            e.FireEvent("BAG_UPDATE_DELAYED")
            local q = n.Prices.GetQuote(item, 10002, true)
            if mode == "mixed" then eq(q.saleValue, 570000) end
            e.FireEvent("MERCHANT_SHOW")
            eq(e.HIVEFarmMerchantSellBtn._review, mode == "missing", mode)
            local sell = mode == "ordinary" or mode == "auctionator" or mode == "naowh"
            eq(n.BagActions.SellBatch(), sell and 1 or 0, mode)
        end
    end)

    test("An enchanter needs a material quote from active sources before selling soulbound boss gear", function()
        for _, mode in ipairs({ "missing", "throws", "offline", "direct", "recheck", "late", "disabled", "vendor" }) do
            local e, n, b = setup(true)
            local m, api = e.state.items[10002], e.Auctionator.API.v1
            m.quality, m.bindType = 3, 1
            local quote = mode == "recheck" and 3000 or nil
            local function get()
                if mode == "throws" then error("source unavailable") end
                return quote
            end
            api.GetDisenchantPriceByItemLink = get
            if mode ~= "direct" then api.GetAuctionPriceByItemLink = function() return nil end end
            if mode == "disabled" then n.db.prices.enabled.auctionator = false end
            if mode == "vendor" then n.db.prices.priority = { "vendor" } end
            if mode == "offline" then
                e.Auctionator = nil
                e.GoldwrightAPI = { IsReady = function() return false end, GetPrice = get }
            end
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].isBound = true
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            if mode == "recheck" then eq(#n.BagActions.GetMerchantQueue(), 1); quote = nil end
            local vendorOnly = mode == "vendor" or mode == "disabled"
            eq(n.BagActions.SellBatch(), vendorOnly and 1 or 0, mode)
            if not vendorOnly then eq(n.Prices.GetQuote(link, 10002, true).deStatus, "missing", mode) end
            if mode == "late" then
                quote = 80000
                n.BagActions.RefreshMerchantButton()
                eq(n.BagActions.SellBatch(), 0)
                eq(n.Disenchant.Scan(true)[1].deValue, 76000)
                quote = 3000
                n.BagActions.RefreshMerchantButton()
                eq(n.BagActions.SellBatch(), 1)
            end
        end
    end)

    test("A missing auction listing can only release a proven green item once, and only without a better known value", function()
        for _, mode in ipairs({ "choose", "quote", "material", "cheapDE", "closed", "changed", "omitted", "blue", "lost", "stale", "bind", "noDetails", "set" }) do
            local e, n, b = setup(mode == "material" or mode == "cheapDE")
            local price = (mode == "lost" or mode == "stale") and 600000 or nil
            local api = e.Auctionator.API.v1
            api.GetAuctionPriceByItemLink = function() return price end
            if mode == "stale" then api.GetAuctionAgeByItemLink = function() return 500 end end
            if mode == "cheapDE" then api.GetDisenchantPriceByItemLink = function() return 7000 end end
            if mode == "blue" then e.state.items[10002].quality = 3 end
            b[1] = gear()
            n.Tracker.StartSession()
            b[2] = gear()
            if mode == "set" then b[2].inSet = true end
            if mode == "noDetails" then
                b[2].hyperlink = "|cff1eff00|Hitem:10002|h[Boots]|h|r"
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(b[2].hyperlink))
            else receipt(e) end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "lost" then price = nil end
            eq(#n.Disenchant.Scan(true), 0, mode)
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), 0, mode)
            local btn = e.HIVEFarmMerchantSellBtn
            btn:Click()
            local p = e.HIVEFarmMerchantReview
            if mode == "blue" or mode == "lost" or mode == "stale" or mode == "material" or mode == "set" or mode == "noDetails" then
                eq(p, nil, mode)
                if mode == "material" then
                    n.BagActions.ShowMerchantTooltip(btn)
                    assert(table.concat(e.GameTooltip.lines, "\n"):find(n.L.MERCHANT_NO_COMPARISON, 1, true))
                    price = 8000
                    n.Disenchant.Scan(true)
                    eq(#n.Disenchant.GetQueue(), 1)
                    eq(n.BagActions.SellBatch(), 0)
                end
            else
                eq(btn.label:GetText(), n.L.MERCHANT_REVIEW_PRICE, mode)
                eq(#p.items, 1)
                eq(p.items[1].slot, 2)
                eq(next(p.picks), nil)
                if mode ~= "omitted" then p.rows[1]:Click() end
                p.apply:Click()
                eq(#e.state.soldItems, 0)
                if mode == "quote" then price = 600000 end
                if mode == "bind" then b[2].isBound = true end
                if mode == "changed" then b[2] = gear() end
                if mode == "closed" then e.FireEvent("MERCHANT_CLOSED"); e.FireEvent("MERCHANT_SHOW") end
                btn:Click()
            end
            local sold = mode == "choose" or mode == "cheapDE"
            eq(#e.state.soldItems, sold and 1 or 0, mode)
            if sold then
                eq(e.state.soldItems[1].slot, 2)
                eq(n.db.session.items[n.Tracker.ItemKey(link, 10002)].soldCount, 1)
            end
            eq(n.Prices.IsVendorOverride(10002, n.Tracker.ItemKey(link, 10002)), false)
            assert(b[1])
        end
    end)

    test("Soulbound review matches unsold quantities on migration and when another copy appears later", function()
        for _, mode in ipairs({ "before", "after", "open", "applied", "filtered" }) do
            local e, n, b, btn = recover(2, function(_, ns, bag)
                local entry = ns.db.session.items[ns.Tracker.ItemKey(link, 10002)]
                if mode == "filtered" then entry.count, entry.filteredCount = 1, 1
                else
                    entry.soldCount, entry.soldCopper = 1, 8000
                    if mode ~= "before" then bag[2] = nil end
                end
            end)
            finishLoad(e)
            if mode == "before" then
                eq(next(n.db.session.lootReview[n.CharKey()]), nil, mode)
                eq(btn._review, false, mode)
            elseif mode == "filtered" then
                btn:Click()
                eq(#e.HIVEFarmMerchantReview.items, 2, mode)
            else
                eq(btn._review, true, mode)
                if mode ~= "after" then
                    btn:Click()
                    local p = e.HIVEFarmMerchantReview
                    p.rows[1]:Click()
                    if mode == "applied" then p.apply:Click() end
                end
                b[2] = gear()
                b[2].isBound = true
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(btn._review, false, mode)
                eq(#n.BagActions.GetMerchantQueue(), 0, mode)
                if e.HIVEFarmMerchantReview then eq(e.HIVEFarmMerchantReview:IsShown(), false) end
                btn:Click()
            end
            eq(#e.state.soldItems, 0)
        end
    end)

    test("Selling an older reviewed drop reduces the remaining allowance without changing tracked earnings", function()
        local e, n, b, btn = recover(2)
        finishLoad(e)
        local before = n.Tracker.GetStats().itemCopper
        local received = n.Tracker.GetStats().receivedCopper
        btn:Click()
        local p = e.HIVEFarmMerchantReview
        p.rows[1]:Click()
        p.apply:Click()
        btn:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#e.state.soldItems, 1)
        eq(n.Tracker.GetStats().itemCopper, before)
        eq(n.Tracker.GetStats().receivedCopper, received)
        eq(btn._review, true)
        b[3] = gear(); b[3].isBound = true
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(btn._review, false, "more copies than unresolved loot")
        eq(n.BagActions.SellBatch(), 0)
    end)

    test("A merchant press does not carry over to another visit even for the same offer", function()
        local e, n = zulFarrak(1)
        e.MerchantFrame:Show()
        e.FireEvent("MERCHANT_SHOW")
        local button = e.HIVEFarmMerchantSellBtn
        eq(button.label:GetText(), n.L.MERCHANT_SELL_BTN)
        button._scripts.OnMouseDown(button, "LeftButton")
        e.FireEvent("MERCHANT_CLOSED")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        e.FireEvent("MERCHANT_SHOW")
        button:Click()
        eq(#e.state.soldItems, 0)
        button._scripts.OnMouseDown(button, "LeftButton")
        button:Click()
        eq(#e.state.soldItems, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("A held sale stops at New even when the exact stack stays in the merchant queue", function()
        local e, n = zulFarrak(1)
        e.MerchantFrame:Show()
        e.FireEvent("MERCHANT_SHOW")
        local button = e.HIVEFarmMerchantSellBtn
        button._scripts.OnMouseDown(button, "LeftButton")
        n.Tracker.ResetSession(false)
        button:Click()
        eq(#e.state.soldItems, 0)
        button._scripts.OnMouseDown(button, "LeftButton")
        button:Click()
        eq(#e.state.soldItems, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("The offer cannot inherit a press from another page, selection or visit", function()
        for _, change in ipairs({ "page", "picked", "reopen" }) do
            local e, n, _, button = recover(10)
            button:Click()
            local p = e.HIVEFarmMerchantReview
            p.rows[1]:Click()
            p.apply._scripts.OnMouseDown(p.apply, "LeftButton")
            if change == "page" then
                p.next:Click()
            elseif change == "picked" then
                p.rows[2]:Click()
            else
                e.FireEvent("MERCHANT_CLOSED")
                e.FireEvent("MERCHANT_SHOW")
                button:Click()
                p.rows[2]:Click()
            end
            p.apply:Click()
            eq(p:IsShown(), true, change)
            eq(#n.BagActions.GetMerchantQueue(), 0)
            p.apply._scripts.OnMouseDown(p.apply, "LeftButton")
            p.apply:Click()
            eq(p:IsShown(), false)
            eq(#n.BagActions.GetMerchantQueue(), change == "picked" and 2 or 1)
            eq(#e.state.soldItems, 0)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Merchant review cannot redirect a press to another page, row or reopened list", function()
        for _, mode in ipairs({ "row", "switch", "back", "reopen" }) do
            local e, _, _, btn = recover(10)
            btn:Click()
            local p = e.HIVEFarmMerchantReview
            local row = p.rows[1]
            local pressedGUID = row.item.guid
            local control = mode == "switch" and row.toggle or row
            if control._scripts.OnMouseDown then control._scripts.OnMouseDown(control, "LeftButton") end
            if mode == "reopen" then p:Hide(); btn:Click()
            else
                p._scripts.OnMouseWheel(p, -1)
                assert(row.item.guid ~= pressedGUID)
                if mode == "back" then p.prev:Click() end
            end
            control:Click()
            eq(next(p.picks), nil, mode)
            eq(p.apply._disabled, true, mode)
            control:Click()
            eq(next(p.picks), row.item.guid, mode)
            eq(#e.state.soldItems, 0)
        end
    end)

    test("A burst of ten distinct drops costs at most four full scans in either event order", function()
        for _, bagFirst in ipairs({ true, false }) do
            local e, n, b = setup(true)
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 3000 end
            e.Auctionator.API.v1.IsAuctionDataExactByItemLink = function() return true end
            e.Auctionator.Utilities.DBKeyFromLink = function(l, callback)
                local id = l:match("item:(%d+)")
                callback({ "gr:" .. id .. ":5", id })
            end
            e.state.bags[0].slots = 20
            for i = 1, 4 do e.state.bags[i] = { slots = 16, bagType = 0, items = {} } end
            n.Tracker.StartSession()
            local reads, get = 0, e.C_Container.GetContainerItemInfo
            e.C_Container.GetContainerItemInfo = function(...)
                reads = reads + 1
                return get(...)
            end
            local before = #e.state.timers
            for i = 1, 10 do
                local id = 10002 + i
                local l = link:gsub("10002", tostring(id))
                e.state.items[id] = { id = id, name = "Boots", link = l, quality = 2,
                    icon = 132535, sellPrice = 8000, bindType = 2, classID = 4 }
                b[i] = { itemID = id, stackCount = 1, hyperlink = l, isBound = false }
            end
            if bagFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
            for i = 1, 10 do e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(b[i].hyperlink)) end
            if not bagFirst then
                eq(reads, 0)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            for i = before + 1, #e.state.timers do
                if e.state.timers[i].delay == 0 then e.state.timers[i].cb() end
            end
            eq(#n.Disenchant.GetQueue(), 10)
            assert(reads <= 84 * 4, "bag reads per burst: " .. reads .. ", bag first: " .. tostring(bagFirst))
        end
    end)

    local function startRoll(rollTime, handle)
        local e, n, b = setup(false)
        n.db.hud.dropAlert = false
        local m = e.state.items[10002]
        m.bindType, m.quality = 1, 3
        b[1] = gear()
        b[1].isBound = true
        e.state.inInstance, e.state.instanceType, e.state.instanceName, e.state.instanceID = true, "party", "Zul'Farrak", 209
        e.FireEvent("PLAYER_ENTERING_WORLD")
        n.Tracker.StartSession()
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 180
        e.GetLootRollItemLink = function() return link end
        e.FireEvent("START_LOOT_ROLL", 45, rollTime or 60000, handle)
        return e, n, b, n.Tracker.ItemKey(link, 10002)
    end

    test("Consuming an early drop removes only that unit from the unresolved map", function()
        local e, n, b = setup(false)
        local meta = e.state.items[10002]
        meta.classID, meta.quality, meta.bindType = 15, 0, 0
        e.state.bags[0].slots = 2
        n.Tracker.StartSession()
        e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 0, ""
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        for i = 1, 2 do b[i] = gear(); receipt(e) end
        e.FireEvent("BAG_UPDATE_DELAYED")
        local btn = n.HUD.GetJunkButton()
        eq(btn:IsShown(), true)
        btn:Click()
        eq(btn.label:GetText(), btn._junk.stackCount .. "× " .. btn._junk.name)
        eq(btn.valFs:GetText(), n.L.JUNK_CONFIRM)
        btn:Click()
        eq(#e.state.deletedItems, 1)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.state.now = e.state.now + 2
        e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
        e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
        eq(n.Tracker.PendingMapStart(), nil)
        local entry = n.Tracker.GetSortedItems()[1]
        eq(entry.count, 1)
        eq(n.Tracker.GetRunState().copper, 8000)
        eq(entry.zoneCounts["inst:209"], 1)
    end)

    test("Only matching roll wins take precedence over a container, including stacks in town", function()
        for _, mode in ipairs({ "single", "stack", "chat", "unknown", "wrong", "pushed", "missing", "other", "expired", "hud" }) do
            local e, n, b = setup(false)
            n.db.hud.dropAlert = false
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            local meta = e.state.items[10002]
            local qty = mode == "single" and 1 or 2
            if qty == 2 then meta.classID, meta.quality = 7, 1 end
            meta.bindType = 1
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            n.Tracker.StartSession()
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 180
            e.GetLootRollItemLink = function() return link end
            if mode ~= "unknown" then
                e.GetLootRollItemInfo = function() return 132535, "Cloth", qty end
            end
            e.FireEvent("START_LOOT_ROLL", 42, 60000, 12)
            e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", true
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            if mode ~= "chat" then e.FireEvent("LOOT_OPENED", true, true) end
            if mode == "hud" then
                assert(n.Tracker.ContainerOpened({ session = n.db.session, at = e.state.now, origin = { zone = "inst:349" } }))
            elseif mode == "expired" then e.state.now = e.state.now + 64 end
            if mode ~= "missing" and mode ~= "chat" then
                e.FireEvent("LOOT_ITEM_ROLL_WON", mode == "other" and clam or link, mode == "wrong" and 1 or qty, 1, 99, false)
            end
            eq(n.Tracker.GetStats().itemCopper, 0, "a win alone is not loot")
            b[1] = gear()
            b[1].stackCount, b[1].isBound = qty, true
            local msg = qty == 1 and e.LOOT_ITEM_SELF:format(link) or e.LOOT_ITEM_SELF_MULTIPLE:format(link, qty)
            e.FireEvent("CHAT_MSG_LOOT", mode == "pushed" and e.LOOT_ITEM_PUSHED_SELF:format(link) or msg)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local tracked = mode == "single" or mode == "stack" or mode == "unknown" or mode == "chat" or mode == "hud"
            local value = tracked and qty * 8000 or 0
            eq(n.Tracker.GetStats().itemCopper, value, mode)
            eq(n.Tracker.GetRunHistory()[1].copper, value, mode)
            eq(n.db.session.running, false)
            if tracked then
                local row = n.Tracker.GetSortedItems()[1]
                eq(row.zoneCounts["inst:209"], qty)
                eq(row.zoneCounts["inst:349"], nil)
                e.FireEvent("LOOT_CLOSED")
                e.FireEvent("LOOT_ITEM_ROLL_WON", link, qty, 1, 99, false)
                eq(n.Tracker.GetStats().itemCopper, value, mode)
            end
        end
    end)

    test("A winning roll follows the corpse-paused run without adding outside loot or ghost time", function()
        local e, n, b = startRoll()
        e.state.inInstance, e.state.instanceType, e.state.deadOrGhost = false, "none", true
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        b[2] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
        e.state.now = e.state.now + 20
        eq(n.Tracker.GetRunState().elapsed, 180)
        e.state.inInstance, e.state.instanceType, e.state.deadOrGhost = true, "party", false
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.state.now = e.state.now + 20
        e.state.inInstance, e.state.instanceType = false, "none"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        local h = n.Tracker.GetRunHistory()
        eq(h[1].duration, 200)
        eq(h[1].copper, 8000)
        eq(n.db.lifetime.zones["inst:209"].measuredCopper, 8000)
        eq(n.Tracker.GetStats().gross, 18000)
    end)

    test("Roll duration and completion only reserve the correct loot through the win message", function()
        for _, case in ipairs({
            { 60000, 78, nil, false }, { 60000, 12, 72, false },
            { 60000, 12, 73, true }, { 60000, 2, 72, true },
            { 150000, 135, nil, true }, { 5000, 9, nil, false },
        }) do
            local e, n, b, key = startRoll(case[1], 72)
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
            if case[3] then e.FireEvent("LOOT_ROLLS_COMPLETE", case[3]) end
            e.state.now = e.state.now + case[2]
            e.state.inInstance, e.state.instanceType = true, "party"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            eq(n.Tracker.AwaitingLoot(n.db.session, key, true), case[4])
            b[2] = gear(); b[2].isBound = true
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.db.runHistory[1].copper, case[4] and 8000 or 0)
            eq(n.Tracker.GetRunState().copper, case[4] and 0 or 8000)
            eq(n.db.run.hadActivity, not case[4])
            eq(n.Tracker.GetStats().itemCopper, 8000)
            eq(n.Tracker.AwaitingLoot(n.db.session, key, true), false)
        end
    end)

    test("Outstanding roll follows the portal, including receipt inside the loading screen, never a pre-existing identical item", function()
        for _, mode in ipairs({ "late", "early", "loading", "before", "arrival", "gap", "cancel", "old", "new", "expired" }) do
            local e, n, b, key = startRoll()
            if mode == "before" then receipt(e) end
            e.FireEvent("PLAYER_LEAVING_WORLD")
            e.state.inInstance, e.state.instanceType = false, "none"
            if mode == "loading" then receipt(e) end
            if mode == "cancel" then e.FireEvent("CANCEL_LOOT_ROLL", 45) end
            if mode == "gap" then e.state.bags[0].slots = 0 end
            if mode == "arrival" then b[2] = gear(); b[2].isBound = true end
            e.state.now = e.state.now + 5
            e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            if mode == "new" then n.Tracker.ResetSession(true) end
            if mode == "expired" then e.state.now = e.state.now + 200 end
            if mode == "late" then finishLoad(e) end
            eq(n.db.session.running, mode == "new", "the roll may still land while the clock stands")
            if mode == "early" then
                b[2] = gear(); b[2].isBound = true
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            if mode ~= "loading" and mode ~= "before" then receipt(e) end
            e.state.bags[0].slots = 16
            if not b[2] and mode ~= "old" then b[2] = gear(); b[2].isBound = true end
            e.FireEvent("BAG_UPDATE_DELAYED")
            finishLoad(e)
            e.FireEvent("MERCHANT_SHOW")
            if mode == "cancel" or mode == "expired" or mode == "old" then
                eq(n.BagActions.SellBatch(), 0, mode)
            else
                eq(n.Tracker.GetStats().itemCopper, 8000, mode)
                if mode ~= "new" then eq(n.db.session.items[key].zoneCounts["inst:209"], 1, mode) end
                eq(n.BagActions.SellBatch(), 1, mode)
                eq(e.state.soldItems[1].slot, 2)
            end
            assert(b[1])
        end
    end)

    test("Repairs count once while resting and never after a manual or AFK pause", function()
        for _, mode in ipairs({ "resting", "manual", "afk", "ready" }) do
            local e, n = boot({ locale = "enUS" })
            if mode ~= "ready" then n.Tracker.StartSession() end
            e.state.now = e.state.now + 240
            e.state.resting = true
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            if mode == "manual" then n.Tracker.PauseSession() end
            if mode == "afk" then n.Tracker.PauseSession("afk") end
            local before = n.Tracker.GetStats().elapsed
            e.state.repairCost = 15000
            e.FireEvent("MERCHANT_SHOW")
            e.RepairAllItems(false)
            e.FireEvent("PLAYER_MONEY")
            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
            e.FireEvent("MERCHANT_CLOSED")
            e.state.now = e.state.now + 5
            e.state.repairCost = 20000
            e.FireEvent("MERCHANT_SHOW")
            e.state.money = e.state.money - 7000
            e.FireEvent("PLAYER_MONEY")
            e.state.repairCost = 13000
            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
            e.state.repairCost = 11000
            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
            e.state.money = e.state.money - 2000
            e.FireEvent("PLAYER_MONEY")
            e.FireEvent("MERCHANT_CLOSED")
            eq(n.Tracker.GetStats().repairCopper, mode == "resting" and 24000 or 0, mode)
            eq(n.Tracker.GetStats().elapsed, before, mode)
            eq(n.db.session.running, false, mode)
        end
    end)

    test("An exact city roll can finish during a merchant visit without admitting purchases or a bank transfer", function()
        for _, mode in ipairs({ "chat", "bag", "close", "between", "bank", "buy", "other", "dupe", "old" }) do
            local e, n, b, key = startRoll()
            e.FireEvent("PLAYER_LEAVING_WORLD")
            e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", true
            e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            finishLoad(e)
            if mode == "between" then receipt(e) end
            e.FireEvent("MERCHANT_SHOW")
            if mode == "bank" then e.FireEvent("BANKFRAME_OPENED") end
            if mode == "bag" then
                b[2] = gear(); b[2].isBound = true
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            if mode == "buy" then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(link))
            elseif mode == "other" then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link:gsub("%-19:", "-20:")))
            elseif mode ~= "between" then receipt(e) end
            if mode == "bank" then e.FireEvent("BANKFRAME_CLOSED") end
            if mode == "close" then e.FireEvent("MERCHANT_CLOSED") end
            if not b[2] and mode ~= "old" then b[2] = gear(); b[2].isBound = true end
            if mode == "dupe" then b[3] = gear(); b[3].isBound = true end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode ~= "close" then e.FireEvent("MERCHANT_CLOSED") end
            e.FireEvent("MERCHANT_SHOW")
            eq(n.db.session.running, false)
            local received = mode ~= "bank" and mode ~= "buy" and mode ~= "other"
            eq(n.Tracker.GetStats().itemCopper, received and 8000 or 0, mode)
            if received then eq(n.db.session.items[key].zoneCounts["inst:209"], 1, mode) end
            local sell = received and mode ~= "old" and mode ~= "dupe"
            eq(n.BagActions.SellBatch(), sell and 1 or 0, mode)
            if sell then eq(e.state.soldItems[1].slot, 2) end
            assert(b[1])
        end
    end)

    test("Unconfirmed rolls do not claim identical fresh world drops after a reset", function()
        for _, when in ipairs({ "other", "same", "fast", "confirmed", "both" }) do
            local e, n, b = startRoll()
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
            e.state.now = e.state.now + 10
            e.state.inInstance, e.state.instanceType = true, "party"
            if when == "other" then e.state.instanceID, e.state.instanceName = 349, "Maraudon" end
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("PLAYER_REGEN_DISABLED")
            if when ~= "fast" then e.FireEvent("LOOT_OPENED", true, false) end
            if when == "confirmed" then e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false) end
            b[2] = gear()
            b[2].isBound = true
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("LOOT_CLOSED")
            if when == "both" then
                b[3] = gear()
                b[3].isBound = true
                e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
            else
                e.FireEvent("CANCEL_LOOT_ROLL", 45)
            end
            eq(n.Tracker.GetRunState().copper, when == "confirmed" and 0 or 8000, when)
            local previous = (when == "confirmed" or when == "both") and 8000 or 0
            eq(n.Tracker.GetRunHistory()[1].copper, previous, when)
            eq(n.db.lifetime.zones["inst:209"].samples[1].copper, previous)
            eq(n.Tracker.GetStats().itemCopper, when == "both" and 16000 or 8000, when)
        end
    end)

    test("A roll from the previous copy cannot enter a fresh run of the same dungeon", function()
        local e, n, b, key = startRoll()
        local prior = n.db.run
        e.state.inInstance, e.state.instanceType = false, "none"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
        e.state.now = e.state.now + 11
        e.state.inInstance, e.state.instanceType = true, "party"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        assert(n.db.run and n.db.run ~= prior)
        b[2] = gear(); b[2].isBound = true
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Tracker.GetRunState().copper, 0)
        eq(n.db.run.hadActivity, false)
        eq(n.db.session.items[key].zoneCounts["inst:209"], 1)
        eq(n.Tracker.GetStats().itemCopper, 8000)
        eq(#n.BagActions.ScanMerchant(), 1)
        eq(n.Tracker.GetRunHistory()[1].copper, 8000, "the pending roll belongs to the previous copy")
        local zone = n.db.lifetime.zones["inst:209"]
        eq(zone.measuredRuns, 1)
        eq(zone.measuredSec, 180)
        eq(zone.measuredCopper, 8000)
        eq(#zone.samples, 1)
        eq(zone.samples[1].copper, 8000)
        eq(zone.samples[1].confirmed, 8000)
    end)

    test("A pushed self message alone can never set a personal best or count as a dungeon drop", function()
        local e, n, b = setup(false)
        n.Tracker.StartSession()
        e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.state.now = e.state.now + 121
        b[1] = gear()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(link))
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.db.run.hadActivity, false)
        eq(n.Tracker.GetRunState().copper, 0)
        eq(#n.BagActions.ScanMerchant(), 0, "a quest reward is not permission to sell")
        e.state.inInstance, e.state.instanceType = false, "none"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        eq(#n.Tracker.GetRunHistory(), 0)
    end)

    test("A verified disenchant in town replaces the gear with its actual materials in the original zone", function()
        local shard = "|cff0070dd|Hitem:14344::::::::60:::::::|h[Large Brilliant Shard]|h|r"
        for _, when in ipairs({ "chat", "bag", "first", "delayed", "failed", "manual", "pushed", "wrong", "new", "outside", "noCast", "unchanged", "midcast", "midcastBag" }) do
            local e, n, b, btn = setup(true)
            n.db.hud.dropAlert = false
            n.db.prices.bopUseDisenchant = false
            local meta = e.state.items[10002]
            meta.bindType, meta.quality, meta.itemLevel = 1, 3, 60
            e.state.items[14344] = { id = 14344, link = shard, name = "Large Brilliant Shard",
                quality = 3, icon = 132892, sellPrice = 5000, classID = 7, bindType = 0 }
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function(_, l) if l == shard then return 20000 end end
            e.state.inInstance, e.state.instanceType, e.state.instanceName, e.state.instanceID = true, "party", "Zul'Farrak", 209
            e.FireEvent("PLAYER_ENTERING_WORLD")
            n.Tracker.StartSession()
            b[1] = gear(); b[1].isBound = true
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.now = e.state.now + 180
            e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", when ~= "outside"
            e.FireEvent("PLAYER_ENTERING_WORLD")
            eq(n.Tracker.GetStats().itemCopper, 8000)
            if when == "manual" then n.Tracker.PauseSession() end
            if when == "manual" then
                eq(btn:IsShown(), false)
                btn:Click()
                eq(#e.state.secureClicks, 0)
            elseif when ~= "noCast" then
                btn:Click()
                eq(e.state.secureClicks[1].spell, 13262)
            end
            local midcast = when == "midcast" or when == "midcastBag"
            if midcast then
                n.Tracker.PauseSession()
                receipt(e) -- unrelated loot during the spell does not belong to this session
                eq(n.Tracker.GetStats().itemCopper, 8000, when)
            end
            local function success() e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262) end
            if when == "failed" then e.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "cast", 13262)
            elseif when ~= "first" and when ~= "midcastBag" then success() end
            if when == "new" then n.Tracker.ResetSession(false) end
            if when == "delayed" then e.state.now = e.state.now + 8 end
            b[2] = { itemID = 14344, stackCount = 1, hyperlink = shard }
            if when == "bag" or when == "first" or when == "midcastBag" then
                b[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            if when == "pushed" then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(shard))
            elseif when == "wrong" then receipt(e)
            else e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(shard)) end
            if when == "first" or when == "midcastBag" then success() end
            if when ~= "unchanged" then b[1] = nil end
            e.FireEvent("BAG_UPDATE_DELAYED")
            local tracked = midcast or when == "chat" or when == "bag" or when == "first" or when == "outside"
            local removed = tracked or when == "wrong" or when == "pushed" or when == "new"
            eq(n.Tracker.GetStats().itemCopper, tracked and 19000 or (removed and 0 or 8000), when)
            if when ~= "outside" then
                eq(n.db.session.running, false)
                if when ~= "new" then eq(n.Tracker.GetElapsed(), 180) end
            end
            local key = n.Tracker.ItemKey(shard, 14344)
            if tracked then
                eq(n.db.session.items[key].zoneCounts["inst:209"], 1)
                eq(n.LootIdentity.Owns(b[2].guid, key, 1), true, when)
                eq(n.Tracker.GetRunHistory()[1].copper, 8000)
            else eq(n.db.session.items[key], nil, when) end
        end
    end)

    test("A reset alt with an empty realm cannot lose or inherit a farmer's partially recorded RC loot", function()
        local owner, farmer, alt = "Shared-", "Player-1-A5001", "Player-1-A5002"
        local key, at = "item:10002:-19", 1700000900
        local function saved()
            local session = { running = false, autoPauseReason = "resting", startedAt = at - 900, lootSerial = 2,
                items = {}, recent = {}, lootGuids = { [owner] = { first = { key = key,
                    count = 1, run = 2, zone = "inst:209" } } }, lootReview = { [owner] = {} },
                carried = { [owner] = { onAlt = true } } }
            for i = 1, 4 do
                local id = 10001 + i
                local k = "item:" .. id .. ":-19"
                local l = link:gsub("10002", tostring(id))
                local t = i == 2 and at - 700 or at - 40
                session.items[k] = { key = k, id = id, link = l, name = "Boots", quality = 3, unitValue = 8000,
                    totalValue = 8000, count = 1, source = "VND", lastAt = t,
                    zoneKey = "inst:209", zoneCounts = { ["inst:209"] = 1 } }
                session.recent[i] = { key = k, link = l, qty = 1, at = t, zone = "inst:209", run = i == 2 and 1 or 2 }
            end
            return { session = session, runHistory = { { char = "Shared", owner = owner, at = at, key = "209",
                name = "Zul'Farrak", instanceID = 209, duration = 300, copper = 24000 } } }
        end
        local function enter(db, who, guids, fault)
            local e, n = boot({ playerGUID = who, charName = "Shared", realm = "", locale = "enUS",
                skipWorld = true, savedDB = db, now = at + 35 })
            local items = {}
            for i, guid in ipairs(guids) do
                local id = 10001 + math.min(i, 4)
                local l = link:gsub("10002", tostring(id))
                items[i] = { guid = guid, itemID = id, stackCount = 1, hyperlink = l, isBound = true }
                e.state.items[id] = { id = id, name = "Boots", link = l, quality = 3,
                    icon = 132535, sellPrice = 8000, bindType = 1, classID = 4 }
            end
            if fault == "equipped" then e.state.equipment[8], items[1] = items[1], nil end
            if fault == "modified" then items[2].hyperlink = old:gsub("10002", "10003") end
            if fault == "outfit" then items[2].inSet = true end
            if fault == "unbound" then items[1].isBound = false end
            e.state.bags[0] = { slots = 16, items = items }
            e.state.resting = true
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            finishLoad(e)
            e.FireEvent("MERCHANT_SHOW")
            return e, n, e.HIVEFarmMerchantSellBtn
        end
        for _, fault in ipairs({ "normal", "equipped", "modified", "outfit", "unbound", "sold", "noRun" }) do
            local db = saved()
            if fault == "sold" then
                local item = db.session.items["item:10003:-19"]
                item.soldCount, item.soldCopper = 1, 8000
            end
            if fault == "noRun" then db.session.recent[2].run = nil end
            local a, x, btn = enter(db, alt, { "onAlt", "old" })
            eq(#x.BagActions.GetMerchantQueue(), 0)
            eq(btn._review, false, "same displayed name cannot claim the other character's history")
            a.FireEvent("PLAYER_LOGOUT")
            local e, n, button = enter(x.db, farmer, { "first", "second", "third", "fourth", "oldCopy" }, fault)
            if fault == "equipped" or fault == "unbound" then
                eq(#n.BagActions.GetMerchantQueue(), 0, fault)
                eq(button._review, false, fault)
            else
                eq(#n.BagActions.GetMerchantQueue(), 1, fault)
                eq(n.BagActions.GetMerchantQueue()[1].guid, "first")
                button:Click()
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(#e.state.soldItems, 1)
                eq(n.db.session.autoPauseReason, "resting")
                eq(button._review, true, fault)
                button:Click()
                local p = e.HIVEFarmMerchantReview
                eq(#p.items, fault == "normal" and 2 or 1, fault)
                for _, item in ipairs(p.items) do
                    assert(item.guid == "third" or (fault == "normal" and item.guid == "second"))
                end
                p.rows[1]:Click()
                p.apply:Click()
                button:Click()
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(#e.state.soldItems, 2)
                eq(#n.Disenchant.GetQueue(), 0)
                e.FireEvent("PLAYER_LOGOUT")
                local _, m, again = enter(n.db, farmer, { "first", "boughtBack", "replacement", "oldCopy" })
                eq(#m.BagActions.GetMerchantQueue(), 0)
                eq(again._review, false, "a second login must not refresh ambiguous permissions")
            end
        end
    end)

    test("A brief incomplete bag snapshot can finish a boss receipt in either event order, even without another bag event", function()
        for _, fault in ipairs({ "free", "slots", "unreadable", "noEvent", "stale", "bank", "equipped", "pause", "cursor", "withdrawal" }) do
            for _, first in ipairs({ true, false }) do
                local e, n, b = setup(false)
                local m = e.state.items[10002]
                m.bindType, m.quality = 1, 3
                b[1] = gear(); b[1].isBound = true
                n.Tracker.StartSession()
                local free = e.C_Container.GetContainerNumFreeSlots
                local start = #e.state.timers
                b[2] = gear(); b[2].isBound = true
                if first then receipt(e) end
                if fault == "slots" then
                    e.state.bags[0].slots = 0
                elseif fault == "unreadable" then
                    b[3] = { stackCount = 1 }
                else
                    e.C_Container.GetContainerNumFreeSlots = function() return 15 end
                end
                if fault ~= "noEvent" then e.FireEvent("BAG_UPDATE_DELAYED") end
                if not first then receipt(e) end
                eq(#n.BagActions.ScanMerchant(), 0, "cannot act on a partial view")
                if fault == "stale" then e.state.now = e.state.now + 3 end
                if fault == "bank" or fault == "withdrawal" then
                    e.FireEvent("BANKFRAME_OPENED")
                    e.FireEvent("BANKFRAME_CLOSED")
                elseif fault == "equipped" then
                    e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 8, true)
                elseif fault == "pause" then
                    n.Tracker.PauseSession()
                    n.Tracker.StartSession()
                elseif fault == "cursor" then
                    e.CursorHasItem = function() return true end
                    n.LootIdentity.Refresh()
                    e.CursorHasItem = function() return false end
                end
                e.C_Container.GetContainerNumFreeSlots = free
                e.state.bags[0].slots, b[3] = 16, nil
                if fault == "withdrawal" then receipt(e) end
                for i = start + 1, #e.state.timers do
                    local t = e.state.timers[i]
                    if t.delay <= 0.25 then t.cb() end
                end
                local expected = fault == "free" or fault == "slots" or fault == "unreadable" or fault == "noEvent"
                if not expected then e.FireEvent("BAG_UPDATE_DELAYED") end
                local offer = n.BagActions.ScanMerchant()
                eq(#offer, expected and 1 or 0, fault .. ", chat first: " .. tostring(first))
                if expected then eq(offer[1].slot, 2) end
            end
        end
    end)

    test("A receipt retry runs at most twice and cannot cross a missing login baseline or New", function()
        for _, fault in ipairs({ "twice", "login", "new", "ordinary" }) do
            local e, n, b = setup(false)
            if fault == "login" then e.state.bags[0].slots = 0 end
            n.Tracker.StartSession()
            local start = #e.state.timers
            receipt(e)
            if fault == "new" then n.Tracker.ResetSession(true) end
            b[1] = gear()
            if fault == "ordinary" then e.FireEvent("BAG_UPDATE_DELAYED") end
            if fault == "twice" then e.state.bags[0].slots = 0 end
            local reads, get = 0, e.C_Container.GetContainerItemInfo
            e.C_Container.GetContainerItemInfo = function(...)
                reads = reads + 1
                return get(...)
            end
            local fired, i = 0, start + 1
            while i <= #e.state.timers and i <= start + 10 do
                local t = e.state.timers[i]
                if t.delay == 0.2 or t.delay == 0.8 then
                    fired = fired + 1
                    t.cb()
                    e.state.bags[0].slots = 16
                end
                i = i + 1
            end
            assert(fired <= 2)
            if fault == "ordinary" then eq(reads, 0, "receipt settled in the normal bag event") end
            e.state.bags[0].slots = 16
            if fault == "login" or fault == "new" then e.FireEvent("BAG_UPDATE_DELAYED") end
            eq(#n.BagActions.ScanMerchant(), (fault == "ordinary" or fault == "twice") and 1 or 0, fault)
        end
    end)

    test("Late roll prices amend one completed sample once, even with multiple rolls, filters or cleared stats", function()
        for _, mode in ipairs({ "one", "two", "filtered", "reset", "delayed" }) do
            local e, n, b, key = startRoll()
            if mode == "two" then e.FireEvent("START_LOOT_ROLL", 46, 60000) end
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local run = n.db.runHistory[1]
            eq(run.copper, 0)
            local meta = e.state.items[10002]
            if mode ~= "delayed" then e.state.items[10002] = nil end
            if mode == "filtered" then n.db.prices.minQuality = 4 end
            local qty = mode == "two" and 2 or 1
            for i = 1, qty do
                b[i + 1] = gear(); b[i + 1].isBound = true
                receipt(e)
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode ~= "delayed" then eq(run.pendingCount, qty, mode) end
            if mode == "reset" then n.Tracker.ResetLifetime() end
            e.state.items[10002] = meta
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 10002, true)
            local value = mode == "filtered" and 0 or 8000 * qty
            eq(run.copper, value, mode)
            eq(run.confirmed, value, mode)
            eq(run.pendingCount, 0, mode)
            eq(n.Tracker.GetStats().itemCopper, value, mode)
            eq(n.LootIdentity.LootedCount(n.db.session.items[key]), qty, mode)
            local z = n.db.lifetime.zones["inst:209"]
            if mode == "reset" then
                eq(z, nil, mode)
            else
                eq(z.measuredRuns, 1, mode)
                eq(z.measuredSec, 180, mode)
                eq(z.measuredCopper, value, mode)
                eq(#z.samples, 1, mode)
                eq(z.samples[1].copper, value, mode)
            end
        end
    end)

    test("Using a second copy removes only its original unsold row from recent loot", function()
        local e, n = setup(false)
        n.Tracker.StartSession()
        local key = n.Tracker.ItemKey(link, 10002)
        local m = e.state.items[10002]
        m.bindType, m.quality = 1, 3
        local s = n.db.session
        for _, id in ipairs({ 209, 349 }) do
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", id
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            n.Tracker.AddLootedItem(link, 10002, 2)
            e.state.now = e.state.now + 180
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
        end
        local entry, older = s.items[key], s.recent[2]
        local source = { zone = older.zone, run = older.run }
        n.Tracker.ConfirmSale({ origin = source, key = key, entry = entry, stackCount = 1, unitPrice = 8000 })
        n.Tracker.DecrementItem(key, 1, source)
        eq(older.qty, 1)
        eq(older.soldCount, 1)
        eq(older.totalValue, 8000)
        eq(s.recent[1].qty, 2)
        n.Tracker.DecrementItem(key, 2, { zone = s.recent[1].zone, run = s.recent[1].run })
        eq(#s.recent, 1)
        eq(s.recent[1], older)
        eq(n.Tracker.GetStats().itemCopper, 8000)
        eq(n.LootIdentity.LootedCount(entry), 0)
    end)

    test("Five group resets retain fifteen proven boss drops and a clam through a city return, leaving old copies alone", function()
        local db, start, main, alt = nil, 1700000000, "Player-1-CAA1", "Player-1-CAA2"
        local kept, other = { gear() }, { gear() }
        kept[1].guid, other[1].guid = "Old-Main", "Old-Alt"
        kept[1].isBound, other[1].isBound = true, true
        local function login(uid, after, inside)
            local e, n = boot({ playerGUID = uid, charName = "Shared", realm = "", locale = "enUS",
                skipWorld = true, savedDB = db, now = start + after })
            db = n.db
            e.state.inGroup, e.state.isLeader = true, uid == alt
            e.state.inInstance, e.state.instanceType = inside, inside and "party" or "none"
            e.state.instanceID, e.state.instanceName = inside and 209 or 0, inside and "Zul'Farrak" or ""
            e.state.resting = not inside
            e.state.items[10002] = { id = 10002, name = "Boots", link = link, quality = 3,
                icon = 132535, sellPrice = 8000, bindType = 1, classID = 4 }
            shell(e)
            e.state.bags[0] = { slots = 20, items = uid == alt and other or kept }
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            finishLoad(e)
            return e, n
        end
        for i = 1, 5 do
            local elapsed = (i - 1) * 750
            local e, n = login(main, elapsed, true)
            if i == 1 then n.Tracker.StartSession() end
            eq(n.db.session.running, true)
            e.state.now = start + elapsed + 570
            for j = 1, 3 do
                local item = gear()
                item.isBound, item.guid = true, "Drop-" .. i .. "-" .. j
                kept[#kept + 1] = item
            end
            if i == 5 then kept[17] = shell(e) end
            if i % 2 == 0 then e.FireEvent("BAG_UPDATE_DELAYED") end
            for _ = 1, 3 do receipt(e) end
            if i == 5 then e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam)) end
            if i % 2 ~= 0 and i ~= 5 then e.FireEvent("BAG_UPDATE_DELAYED") end
            e.state.now = start + elapsed + (i == 5 and 571 or 600)
            e.FireEvent("PLAYER_LEAVING_WORLD")
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = login(alt, elapsed + 630, false)
            eq(select(2, x.Lockouts.GetSlots()), i)
            a.FireEvent("MERCHANT_SHOW")
            eq(#x.BagActions.GetMerchantQueue(), 0)
            eq(a.HIVEFarmMerchantSellBtn._review, false)
            a.FireEvent("MERCHANT_CLOSED")
            a.FireEvent("CHAT_MSG_SYSTEM", a.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
            a.FireEvent("PLAYER_LOGOUT")
        end
        local e, n = login(main, 3750, false)
        eq(n.db.session.autoPauseReason, "resting")
        eq(#n.Tracker.GetRunHistory(), 5)
        eq(n.Tracker.GetStats().runsCompleted, 5)
        eq(select(2, n.Lockouts.GetSlots()), 5)
        eq(n.BagActions.GetHudAction().item.id, 7973)
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 15)
        local button = e.HIVEFarmMerchantSellBtn
        button:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#e.state.soldItems, 12)
        button:Click()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#e.state.soldItems, 15)
        eq(#n.BagActions.GetMerchantQueue(), 0)
        eq(button._review, false)
        eq(kept[1].guid, "Old-Main")
        eq(other[1].guid, "Old-Alt")
        eq(kept[17].itemID, 7973)
    end)

    test("Interrupted bag callbacks cannot reuse earlier slot data after an item moved", function()
        for _, why in ipairs({ "new session", "unlock", "event" }) do
            local e, n, b = setup(true)
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 1)
            local scan = n.Disenchant.Scan
            local inside
            n.Disenchant.Scan = function()
                inside = n.LootIdentity.IsSnapshotFresh()
                error("interrupted during the scan")
            end
            if why == "new session" then
                eq(pcall(n.BagActions.PersistSessionVendorLoot), false)
            elseif why == "unlock" then
                e.FireEvent("ITEM_UNLOCKED", 0, 1)
                eq(pcall(e.state.timers[#e.state.timers].cb), false)
            else
                -- The stub normally surfaces every handler error. Reproduce
                -- WoW's protected event loop for this injected exception.
                local actual = e.pcall
                e.pcall = pcall
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.pcall = actual
            end
            n.Disenchant.Scan = scan
            eq(inside, true, why)
            eq(n.LootIdentity.HasCurrentBagScan(), false, why)
            b[2], b[1] = b[1], gear(true)
            eq(#scan(), 0, why .. " must check the old slot again")
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.LootIdentity.HasCurrentBagScan(), false, why)
            eq(n.Disenchant.GetQueue()[1].slot, 2)
        end
    end)

    test("A reagent bag is part of the same consumable inventory", function()
        local l = "|cffffffff|Hitem:21177::::::::60:::::::|h[Symbol of Kings]|h|r"
        for _, mode in ipairs({ "move", "noGUID", "loading", "fallback" }) do
            local e, n, b = setup(false)
            e.state.items[21177] = { id = 21177, name = "Symbol of Kings", link = l, quality = 1,
                sellPrice = 75, classID = 5, bindType = 0 }
            local reagent = { itemID = 21177, stackCount = 20, hyperlink = l, guid = "reagent" }
            local bag = { slots = 8, items = {}, bagType = 1 }
            e.state.bags[5], b[1] = bag, reagent
            n.db.prices.deductConsumables = true
            n.Tracker.StartSession()
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "noGUID" then reagent.guid = false end
            b[1], bag.items[1] = nil, reagent
            if mode == "loading" then
                e.C_Container.ContainerIDToInventoryID = function(id) return 30 + id end
                e.GetInventoryItemID = function(_, slot) if slot == 35 then return 12345 end end
                bag.slots = 0
            end
            if mode == "fallback" then
                b[2] = gear()
                b[2].guid = false
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 0, mode)
            bag.slots, reagent.stackCount = 8, 15
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 375, mode)
            b[1], bag.items[1] = reagent, nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 375, mode)
        end
    end)

    test("Late potion prices charge only proven uses in the original session, exactly once", function()
        for _, reset in ipairs({ false, true }) do
            local e, n, b = setup(false)
            local l = "|cffffffff|Hitem:13444::::::::60:::::::|h[Major Mana Potion]|h|r"
            e.state.items[13444] = { id = 13444, name = "Major Mana Potion", link = l, quality = 1, sellPrice = 500, bindType = 0, classID = 0 }
            b[1] = { itemID = 13444, stackCount = 5, hyperlink = l }
            n.db.prices.deductConsumables = true
            n.Tracker.StartSession()
            local info = e.C_Item.GetItemInfo
            e.C_Item.GetItemInfo = function() end
            for count = 4, 3, -1 do
                b[1].stackCount = count
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            e.FireEvent("BANKFRAME_OPENED")
            b[1].stackCount = 2
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("BANKFRAME_CLOSED")
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 13444, false)
            if reset then n.Tracker.ResetSession(true) end
            eq(n.Tracker.GetStats().consumableCopper, 0)
            e.C_Item.GetItemInfo = info
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 13444, true)
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 13444, true)
            eq(n.Tracker.GetStats().consumableCopper, reset and 0 or 1000)
        end
    end)

    test("A transfer with an unreadable last bag event invalidates the potion baseline", function()
        local e, n, b = setup(false)
        local l = "|cffffffff|Hitem:13444::::::::60:::::::|h[Major Mana Potion]|h|r"
        e.state.items[13444] = { id = 13444, name = "Major Mana Potion", link = l, quality = 1,
            sellPrice = 500, bindType = 0, classID = 0 }
        b[1] = { itemID = 13444, stackCount = 10, hyperlink = l }
        n.db.prices.deductConsumables = true
        n.Tracker.StartSession()
        e.FireEvent("BANKFRAME_OPENED")
        e.FireEvent("BANKFRAME_CLOSED")
        -- The deposit arrives in the grace period. Quantities are not readable yet.
        b[1].stackCount = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.state.now, b[1].stackCount = e.state.now + 3, 5
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Tracker.GetStats().consumableCopper, 0, "deposit")
        b[1].stackCount = 4
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Tracker.GetStats().consumableCopper, 500, "first proven drink")
    end)

    test("Temporary holes in a potion stack do not turn an entire stack into expenses", function()
        local function check(fault, remaining)
            local e, n, b = setup(true)
            local l = "|cffffffff|Hitem:13444::::::::60:::::::|h[Major Mana Potion]|h|r"
            e.state.items[13444] = { id = 13444, name = "Major Mana Potion", link = l, quality = 1,
                sellPrice = 500, bindType = 0, classID = 0 }
            b[1] = { itemID = 13444, stackCount = 10, hyperlink = l, guid = "potions" }
            n.db.prices.deductConsumables = true
            n.Tracker.StartSession()
            e.FireEvent("BAG_UPDATE_DELAYED")
            local getInfo = e.C_Container.GetContainerItemInfo
            local getClass = e.C_Item.GetItemInfoInstant
            local hidden = {}
            e.state.secretValues[hidden] = true
            if fault == "meta" then e.C_Item.GetItemInfoInstant = function() return nil end end
            if fault == "fallback" then b[1].guid = false end
            e.C_Container.GetContainerItemInfo = function(bag, slot)
                local info = getInfo(bag, slot)
                if bag == 0 and slot == 1 then
                    info = { itemID = info.itemID, stackCount = info.stackCount, hyperlink = info.hyperlink }
                    if fault == "zero" then info.stackCount = 0
                    elseif fault == "fallback" then info.stackCount = nil
                    elseif fault == "secret" then info.stackCount = hidden
                    elseif fault == "error" then error("not ready")
                    elseif fault == "id" then info.itemID = hidden
                    elseif fault == "missing" then return nil
                    elseif fault == "link" then info.hyperlink = hidden
                    elseif fault == "bound" then info.isBound = hidden
                    elseif fault == "lock" then info.isLocked = hidden end
                end
                return info
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 0, fault)
            e.C_Container.GetContainerItemInfo, e.C_Item.GetItemInfoInstant = getInfo, getClass
            b[1].stackCount = remaining
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, (10 - remaining) * 500, fault)
            b[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 5000, fault)
        end
        for _, fault in ipairs({ "zero", "secret", "error", "id", "meta", "missing", "link", "bound", "lock", "fallback" }) do
            check(fault, 10)
            check(fault, 9)
        end
    end)

    test("A missing GUID or loading backpack cannot charge a whole stack of potions", function()
        for _, fault in ipairs({ "potions", "backpack", "unrelated" }) do
            local e, n, b = setup(true)
            local l = "|cffffffff|Hitem:13444::::::::60:::::::|h[Major Mana Potion]|h|r"
            e.state.items[13444] = { id = 13444, name = "Major Mana Potion", link = l, quality = 1,
                sellPrice = 500, bindType = 0, classID = 0 }
            b[1] = { itemID = 13444, stackCount = 10, hyperlink = l, guid = "potions" }
            n.db.prices.deductConsumables = true
            n.Tracker.StartSession()
            e.FireEvent("BAG_UPDATE_DELAYED")
            local slots = e.C_Container.GetContainerNumSlots
            if fault == "backpack" then
                e.C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 0 or slots(bag) end
            elseif fault == "unrelated" then
                b[2] = gear()
                b[2].guid = false
            else
                b[1].guid = false
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 0, fault)
            e.C_Container.GetContainerNumSlots = slots
            b[1].guid, b[1].stackCount = "potions", 9
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 500, fault)
        end
    end)

    test("Auctionator and Goldwright keep separate material ages in either order at the vendor", function()
        for _, reverse in ipairs({ false, true }) do
            local e, n, b = setup(true)
            local expired = true
            e.Auctionator.API.v1.GetAuctionAgeByItemID = function() return 0 end
            e.Auctionator.API.v1.GetDisenchantPriceByItemLink = function(_, l)
                if l:find("item:15058:", 1, true) then return 6000 end
            end
            e.GoldwrightAPI = {
                GetPriceInfo = function(id)
                    return { normal = 6000, time = e.state.now - (expired and id == 14344 and 3 * 86400 or 0) }
                end,
                GetPrice = function(_, kind) if kind == "disenchant" then return 6000 end end,
            }
            n.Tracker.StartSession()
            -- Only the first boss drop has a direct Auctionator estimate.
            for index, id in ipairs({ 15058, 15066 }) do
                local slot = reverse and 3 - index or index
                local l = ("|cnIQ3:|Hitem:%d::::::::60:::::::|h[Boss %d]|h|r"):format(id, index)
                e.state.items[id] = { id = id, name = "Boss " .. index, quality = 3,
                    bindType = 1, link = l, sellPrice = 8000, classID = 4 }
                b[slot] = { itemID = id, stackCount = 1, hyperlink = l, isBound = true }
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(l))
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            local offer = n.BagActions.GetMerchantQueue()
            eq(#offer, 1)
            eq(offer[1].slot, reverse and 2 or 1)
            expired = false
            n.BagActions.RefreshMerchantButton()
            eq(#n.BagActions.GetMerchantQueue(), 2)
            expired = true
            eq(n.BagActions.SellBatch(), 0)
            eq(#n.BagActions.GetMerchantQueue(), 1)
        end
    end)

    test("A failed read during merchant scans must not pin material ages into a later sale", function()
        local e, n, b = setup(true)
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 8000 end
        e.Auctionator.API.v1.GetDisenchantPriceByItemLink = function() return 5000 end
        local stale = false
        e.Auctionator.API.v1.GetAuctionAgeByItemID = function(_,id)
            return stale and id == 16203 and 3 or 0
        end
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(),1,"first offer")
        local remember = n.Prices.RememberQuotes
        n.Prices.RememberQuotes = function() error("simulate a scan interrupted by an addon error") end
        eq(pcall(n.BagActions.ScanMerchant),false)
        n.Prices.RememberQuotes = remember
        stale = true
        eq(#n.BagActions.ScanMerchant(),0,"new scan does not reuse expired material quote")
    end)

    test("An old auction price below the vendor sells recipes and materials but never gear", function()
        for _, class in ipairs({ 9, 7, 0, 4 }) do
            for _, mode in ipairs({ "below", "margin", "above", "lost", "unknownAge", "rises" }) do
                local e, n, b = setup(false)
                local api, meta = e.Auctionator.API.v1, e.state.items[10002]
                meta.classID, meta.quality, meta.bindType = class, 3, class == 4 and 2 or 0
                local vendor = meta.sellPrice
                local price = mode == "above" and vendor * 2 or mode == "margin" and math.floor(vendor * 1.07) or vendor - 1
                api.GetAuctionPriceByItemLink = function() return price end
                api.GetAuctionAgeByItemLink = function() return mode ~= "unknownAge" and 3 or nil end
                n.Tracker.StartSession()
                b[1] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                if mode == "lost" then price = nil end
                e.FireEvent("MERCHANT_SHOW")
                local sells = class ~= 4 and mode ~= "above" and mode ~= "lost"
                local label = class .. " " .. mode
                eq(#n.BagActions.GetMerchantQueue(), sells and 1 or 0, label)
                if mode == "rises" then price, sells = vendor * 2, false end
                e.HIVEFarmMerchantSellBtn:Click()
                eq(#e.state.soldItems, sells and 1 or 0, label)
            end
        end
    end)

    test("An old low price never hides a far higher or lost quote from another source", function()
        for _, mode in ipairs({ "fresh", "old", "slightly", "disabled", "lost", "cleared", "aux",
            "newSource", "upgrade" }) do
            local e, n, b = setup(false)
            local api, meta = e.Auctionator.API.v1, e.state.items[10002]
            meta.classID, meta.bindType = 9, 0
            local first, age, second = 7000, 3, 50000
            if mode == "slightly" then second = 9800 end -- like 49s against a vendor paying 40s
            if mode == "newSource" then first, second = nil, 9800 end
            if mode == "lost" or mode == "cleared" or mode == "upgrade" then first, age, second = 50000, 0, 7000 end
            api.GetAuctionPriceByItemLink = function() return first end
            api.GetAuctionAgeByItemLink = function() return age end
            if mode == "aux" then
                e.AuxForeverAPI = {
                    GetLatestPrice = function() return 50000, 5 end,
                    GetUsualPrice = function() return 7000, 5 end,
                }
            else
                e.NaowhForever = { AuctionPrice = function()
                    return second, e.state.now - (mode == "fresh" and 0 or mode == "slightly" and 86400 or 3 * 86400)
                end }
            end
            if mode == "disabled" then n.db.prices.enabled.naowh = false end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "cleared" then
                first = 7000
                e.FireEvent("AUCTION_HOUSE_CLOSED")
                age = 3
            elseif mode == "lost" then first = nil
            elseif mode == "newSource" then first = 7000
            elseif mode == "upgrade" then
                for _, entry in pairs(n.db.session.items) do entry.hadQuote = true end
                for _, records in pairs(n.db.session.lootGuids) do
                    for _, record in pairs(records) do record.hadQuote = true end
                end
                e.FireEvent("PLAYER_LOGOUT")
                local naowh = e.NaowhForever
                e, n = setup(false, n.db, nil, b)
                e.state.items[10002].classID, e.state.items[10002].bindType = 9, 0
                e.NaowhForever = naowh
                e.Auctionator = nil
                finishLoad(e)
            end
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            e.FireEvent("MERCHANT_SHOW")
            local sells = mode == "slightly" or mode == "disabled" or mode == "cleared"
                or mode == "newSource"
            eq(#n.BagActions.GetMerchantQueue(), sells and 1 or 0, mode)
        end
    end)

    test("New on an alt passes on the newest price evidence, not the farmer's older note", function()
        for _, mode in ipairs({ "rose", "fell" }) do
            local e, n, b = setup(false, nil, "Farm")
            local price, age = mode == "rose" and 7000 or 50000, 0
            local function prices(env)
                env.state.items[10002].classID, env.state.items[10002].bindType = 9, 0
                env.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return price end
                env.Auctionator.API.v1.GetAuctionAgeByItemLink = function() return age end
            end
            prices(e)
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].guid = "FarmedRecipe"
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "fell" then
                e.FireEvent("MERCHANT_SHOW")
                e.FireEvent("MERCHANT_CLOSED")
            end
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = setup(false, n.db, "Bank")
            prices(a)
            price = mode == "rose" and 50000 or 7000
            a.FireEvent("AUCTION_HOUSE_CLOSED")
            price, age = 7000, 3
            if mode == "rose" then a.FireEvent("AUCTION_HOUSE_CLOSED") end
            x.Tracker.ResetSession(false)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = setup(false, x.db, "Farm", b)
            prices(f)
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            eq(#y.BagActions.GetMerchantQueue(), mode == "fell" and 1 or 0, mode)
        end
    end)

    test("New on an alt keeps a farmed recipe on offer when the scan there is old", function()
        for _, case in ipairs({ { 9 }, { 4 }, { 9, "noData" }, { 4, "noData" }, { 9, "forced" }, { 4, "forced" } }) do
            local class, mode = case[1], case[2]
            local e, n, b = setup(false, nil, "Farm")
            local function recipe(env)
                local meta = env.state.items[10002]
                meta.classID, meta.bindType = class, class == 4 and 2 or 0
                env.Auctionator.API.v1.GetAuctionAgeByItemLink = function() return 3 end
            end
            recipe(e)
            n.Tracker.StartSession()
            b[1] = gear()
            b[1].guid = "FarmedRecipe"
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "forced" then n.Tracker.ForceVendorItem(n.Tracker.ItemKey(link, 10002)) end
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = setup(false, n.db, "Bank")
            recipe(a)
            if mode == "noData" then a.state.items[10002] = nil
            else a.FireEvent("AUCTION_HOUSE_CLOSED") end
            x.Tracker.ResetSession(false)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = setup(false, x.db, "Farm", b)
            recipe(f)
            finishLoad(f)
            f.FireEvent("MERCHANT_SHOW")
            eq(#y.BagActions.GetMerchantQueue(), class == 9 and 1 or 0, class .. " " .. (mode or "plain"))
        end
    end)

    test("The vendor takes only the freshly looted soulbound plan from Zul'Farrak, even after New", function()
        local plan = "|cnIQ3:|Hitem:251405::::::::60:1486::1::1:28:5255:::::|h[Plans: Warder's Gloves]|h|r"
        for _, mode in ipairs({ "direct", "reset", "keep", "account", "unbound", "material", "changed" }) do
            local e, n, b = setup(true)
            e.state.items[251405] = { id = 251405, name = "Plans: Warder's Gloves", link = plan,
                quality = 3, sellPrice = 4000, bindType = mode == "account" and 7 or 1,
                classID = mode == "material" and 7 or 9 }
            b[1] = { itemID = 251405, hyperlink = plan, stackCount = 1, isBound = true, guid = "OldPlan" }
            n.Tracker.StartSession()
            b[2] = { itemID = 251405, hyperlink = plan, stackCount = 1, isBound = mode ~= "unbound", guid = "NewPlan" }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(plan))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "keep" then assert(n.Tracker.SetItemRule("item:251405:0", 251405, "vendor", nil, false, plan)) end
            if mode == "reset" then n.Tracker.ResetSession(false) end
            e.FireEvent("MERCHANT_SHOW")
            local sell = mode == "direct" or mode == "reset"
            eq(#n.BagActions.GetMerchantQueue(), (sell or mode == "changed") and 1 or 0, mode)
            if mode == "changed" then
                -- The live slot can change before the cached bag scan catches up.
                b[2] = { itemID = 251405, hyperlink = plan, stackCount = 1, isBound = false, guid = "NewPlan" }
            end
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, sell and 1 or 0, mode)
            if sell then eq(e.state.soldItems[1].slot, 2, mode) end
            eq(n.Tracker.GetStats().salesCopper, mode == "direct" and 4000 or 0, mode)
            assert(b[1])
        end
    end)

    test("White consumables without quotes require one-time consent for the exact fresh stack", function()
        for _, mode in ipairs({ "fresh", "misc", "changed", "moved", "unknown", "before", "after",
            "recipe", "material", "quest", "mixed", "new", "close", "lostQuote" }) do
            local e, n, b = setup(false)
            local meta = e.state.items[10002]
            meta.classID, meta.quality, meta.bindType = 0, 1, 0
            if mode == "misc" then meta.classID = 15 end
            if mode == "material" then meta.classID = 7 end
            if mode == "recipe" then meta.classID = 9 end
            if mode == "unknown" then meta.classID = 5 end
            local price = mode == "lostQuote" and 50000 or nil
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return price end
            b[1] = gear()
            local t = n.Tracker
            t.StartSession()
            if mode == "mixed" then b[1].stackCount = 4
            else
                b[2] = gear()
                b[2].stackCount = 3
                if mode == "quest" then b[2].questInfo = { isQuestItem = true } end
            end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, 3))
            e.FireEvent("BAG_UPDATE_DELAYED")
            price = nil
            e.FireEvent("MERCHANT_SHOW")
            local button = e.HIVEFarmMerchantSellBtn
            eq(n.BagActions.SellBatch(), 0)
            button:Click()
            local p = e.HIVEFarmMerchantReview
            if mode == "recipe" or mode == "material" or mode == "quest" or mode == "unknown"
                or mode == "mixed" or mode == "lostQuote" then
                eq(p, nil, mode)
            else
                eq(button.label:GetText(), n.L.MERCHANT_REVIEW_PRICE)
                eq(#p.items, 1)
                eq(p.rows[1].name:GetText(), "Boots ×3")
                eq(p.rows[1].price:GetText(), n.FormatGold(3 * meta.sellPrice, true))
                eq(p.items[1].slot, 2)
                p.rows[1]:Click()
                if mode == "before" then price = 100000 end
                p.apply:Click()
                eq(#e.state.soldItems, 0)
                if mode == "changed" then b[2].stackCount = 4 end
                if mode == "moved" then b[2], b[3] = nil, b[2] end
                if mode == "after" then price = 100000 end
                if mode == "new" then t.ResetSession(false) end
                if mode == "close" then e.FireEvent("MERCHANT_CLOSED"); e.FireEvent("MERCHANT_SHOW") end
                button:Click()
            end
            local sold = mode == "fresh" or mode == "misc"
            eq(#e.state.soldItems, sold and 1 or 0, mode)
            if sold then
                eq(e.state.soldItems[1].slot, 2)
                eq(t.GetSortedItems()[1].soldCount, 3)
            end
            assert(b[1])
            eq(next(n.db.prices.vendorOverrides), nil)
        end
    end)

    test("Tradeable white and green gear require a fresh exact price or a deliberate choice", function()
        for _, quality in ipairs({ 1, 2 }) do
            for _, mode in ipairs({ "missing", "no-addon", "disabled", "base-only", "rule", "better", "new", "close" }) do
                local e, n, b = setup(false)
                local api = e.Auctionator.API.v1
                e.state.items[10002].quality = quality
                local price
                if mode == "base-only" then api.GetAuctionPriceByItemID = function() return 100 end end
                api.GetAuctionPriceByItemLink = function() return price end
                if mode == "disabled" then n.db.prices.priority = { "vendor" } end
                if mode == "no-addon" then e.Auctionator = nil end
                b[1] = gear()
                n.Tracker.StartSession()
                b[2] = gear()
                receipt(e)
                e.FireEvent("BAG_UPDATE_DELAYED")
                if mode == "rule" then n.Tracker.ToggleVendorOverride(n.Tracker.ItemKey(link, 10002), 10002) end
                e.FireEvent("MERCHANT_SHOW")
                local btn = e.HIVEFarmMerchantSellBtn
                if mode ~= "rule" then
                    eq(n.BagActions.SellBatch(), 0, mode)
                    btn:Click()
                    local panel = e.HIVEFarmMerchantReview
                    eq(#panel.items, 1, mode)
                    eq(next(panel.picks), nil)
                    eq(panel.items[1].slot, 2)
                    eq(panel.items[1].manualReview, "price")
                    panel.rows[1]:Click()
                    panel.apply:Click()
                    eq(#e.state.soldItems, 0)
                    if mode == "new" then n.Tracker.ResetSession(false)
                    elseif mode == "close" then e.FireEvent("MERCHANT_CLOSED"); e.FireEvent("MERCHANT_SHOW")
                    elseif mode == "better" then price = 100000 end
                end
                btn:Click()
                local blocked = mode == "new" or mode == "close" or mode == "better"
                eq(#e.state.soldItems, blocked and 0 or 1, mode)
                assert(b[1])
                if not blocked then eq(e.state.soldItems[1].slot, 2) end
            end
        end
        local e, n, b, btn = setup(true)
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = nil -- material prices alone are insufficient
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        btn:Click()
        eq(#n.Disenchant.GetQueue(), 0)
        eq(#e.state.secureClicks, 0)
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.SellBatch(), 0)
        eq(e.HIVEFarmMerchantSellBtn._review, false)
    end)

    test("Unpriced green gear needs a separate choice without an AH source, even after a source disappears", function()
        local e, n, b = setup(false)
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return 1000 end
        n.Tracker.StartSession()
        b[1] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        local button = e.HIVEFarmMerchantSellBtn
        eq(button.label:GetText(), n.L.MERCHANT_SELL_BTN)
        button._scripts.OnMouseDown(button)
        e.Auctionator = nil
        button:Click()
        eq(#e.state.soldItems, 0)
        eq(#n.BagActions.GetMerchantQueue(), 0, "a known quote that disappears must stay protected")
        e.FireEvent("MERCHANT_CLOSED")
        n.Tracker.ResetSession(true)
        b[2] = gear()
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        eq(button.label:GetText(), n.L.MERCHANT_REVIEW_PRICE)
        button:Click()
        local p = e.HIVEFarmMerchantReview
        eq(#p.items, 1)
        eq(p.items[1].slot, 2)
        eq(next(p.picks), nil)
        p.rows[1]:Click()
        p.apply:Click()
        eq(#e.state.soldItems, 0)
        eq(button.label:GetText(), n.L.MERCHANT_NO_AH)
        button._scripts.OnEnter(button)
        assert(table.concat(e.GameTooltip.lines):find(n.L.MERCHANT_NO_AH_WARN, 1, true))
        button:Click()
        eq(#e.state.soldItems, 1)
        eq(e.state.soldItems[1].slot, 2)
    end)

    test("Confirmed vendor proceeds stay fixed after a crash in auction prices, partial sales, refresh and reload", function()
        for _, mode in ipairs({ "sync", "async", "refused", "moved", "trim" }) do
            local e, n, b = setup(false)
            local price = 600000
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return price end
            local t = n.Tracker
            t.StartSession()
            for i = 1, 2 do b[i] = gear(); receipt(e) end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(t.GetStats().ahEstCopper, 1140000)
            eq(t.GetStats().receivedCopper, 0)
            eq(t.GetStats().unsoldCopper, 1140000)
            local entry = t.GetSortedItems()[1]
            if mode == "trim" then t.ResetLifetime() end
            b[2].isLocked = true
            price = 5000
            e.FireEvent("MERCHANT_SHOW")
            local sell = e.C_Container.UseContainerItem
            if mode == "async" or mode == "refused" then
                e.C_Container.UseContainerItem = function() b[1].isLocked = true end
            elseif mode == "moved" then
                e.C_Container.UseContainerItem = function() b[3], b[1] = b[1], nil end
            end
            e.HIVEFarmMerchantSellBtn:Click()
            if mode == "async" or mode == "refused" then
                eq(entry.soldCount, nil)
                if mode == "async" then b[1] = nil; e.state.money = e.state.money + 8000 else b[1].isLocked = false end
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_CLOSED")
            e.C_Container.UseContainerItem = sell
            b[2].isLocked = false
            local sold = (mode == "refused" or mode == "moved") and 0 or 1
            eq(entry.soldCount or 0, sold, mode)
            eq(t.GetStats().itemCopper, sold * 8000 + (2 - sold) * 570000)
            price = 900000
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            local expected = sold * 8000 + (2 - sold) * 855000
            eq(t.GetStats().gross, expected, mode)
            eq(t.GetStats().vendorCopper, sold * 8000)
            eq(t.GetStats().ahEstCopper, (2 - sold) * 855000)
            eq(t.GetStats().receivedCopper, sold * 8000, mode)
            eq(t.GetStats().unsoldCopper, (2 - sold) * 855000, mode)
            eq(t.GetLifetimeStats().gross, mode == "trim" and 0 or expected)
            eq(n.db.session.recent[2].totalValue, sold == 1 and 8000 or 855000)
            eq(n.db.session.recent[1].totalValue, 855000)
            e.FireEvent("PLAYER_LOGOUT")
            local f, nn = setup(false, n.db, nil, b)
            f.Auctionator = e.Auctionator
            finishLoad(f)
            f.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(nn.Tracker.GetStats().gross, expected, mode)
            price = 5000
            f.FireEvent("MERCHANT_SHOW")
            eq(nn.BagActions.SellBatch(), 2 - sold)
            f.FireEvent("MERCHANT_CLOSED")
            price = 2000000
            f.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(nn.Tracker.GetStats().vendorCopper, 16000, mode)
            eq(nn.Tracker.GetStats().receivedCopper, 16000, mode)
            eq(nn.Tracker.GetStats().unsoldCopper, 0, mode)
            eq(nn.Tracker.GetStats().gross, 16000, mode)
            nn.Window.Show("session")
            local row
            for _, frame in ipairs(f.state.frames) do
                if frame.lootRows and frame.slotRows then row = frame.lootRows[1] end
            end
            eq(row.src:GetText(), nn.L.SRC_CHIP_SOLD)
            row._scripts.OnEnter(row)
            assert(table.concat(f.GameTooltip.lines):find("2 sold", 1, true))
            nn.Tracker.ResetSession(false)
            eq(nn.Tracker.GetLifetimeStats().gross, mode == "trim" and 0 or 16000)
        end
    end)

    test("A late vendor acknowledgement after closing fixes only the clicked sale, never the next visit", function()
        for _, when in ipairs({ "close", "hidden", "reopen", "unlock", "rejected", "moved", "timeout", "location" }) do
            local e, n, b = setup(false)
            local price = 600000
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return price end
            n.Tracker.StartSession()
            b[1] = gear()
            receipt(e)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local entry = n.Tracker.GetSortedItems()[1]
            price = 5000
            e.MerchantFrame:Show()
            e.FireEvent("MERCHANT_SHOW")
            local calls = 0
            local locate = e.C_Item.GetItemLocation
            e.C_Container.UseContainerItem = function()
                calls = calls + 1
                b[1].isLocked = true
                if when == "location" then e.C_Item.GetItemLocation = function() return nil end end
            end
            e.HIVEFarmMerchantSellBtn:Click()
            eq(entry.soldCount, nil, when .. " must wait for actual removal")
            e.C_Item.GetItemLocation = locate
            if when == "hidden" then e.MerchantFrame:Hide() end
            e.FireEvent("MERCHANT_CLOSED")
            if when == "reopen" then e.FireEvent("MERCHANT_SHOW") end
            if when == "moved" then b[2], b[1] = b[1], nil
            elseif when == "timeout" or when == "rejected" or when == "location" then b[1].isLocked = false
            else b[1] = nil; e.state.money = e.state.money + 8000 end
            if when ~= "timeout" then e.FireEvent(when == "unlock" and "ITEM_UNLOCKED" or "BAG_UPDATE_DELAYED", 0, 1) end
            for _, timer in ipairs(e.state.timers) do
                if timer.delay == 0 or timer.delay == 1.5 then timer.cb() end
            end
            if when == "timeout" then b[1] = nil; e.FireEvent("BAG_UPDATE_DELAYED") end
            if when == "reopen" then
                eq(e.HIVEFarmMerchantSellBtn.value:GetText(), n.L.MERCHANT_NO_SALE)
                e.FireEvent("MERCHANT_CLOSED")
            end
            local sale = when == "close" or when == "hidden" or when == "reopen" or when == "unlock"
            eq(entry.soldCount or 0, sale and 1 or 0, when)
            eq(n.Tracker.GetStats().receivedCopper, sale and 8000 or 0, when)
            price = 900000
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(n.Tracker.GetStats().itemCopper, sale and 8000 or 855000, when)
            eq(calls, 1, when)
        end
    end)

    test("A discarded stack debits each source once, even across a stats reset", function()
        for _, reset in ipairs({ false, true }) do
            local e, n, b = setup(false)
            local meta = e.state.items[10002]
            meta.classID, meta.quality, meta.bindType = 15, 0, 0
            n.Tracker.StartSession()
            local function collect(slot, count)
                if b[slot] then b[slot].stackCount = b[slot].stackCount + count
                else b[slot] = gear(); b[slot].stackCount = count end
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, count))
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            e.state.inInstance, e.state.instanceType = true, "party"
            e.state.instanceID, e.state.instanceName = 349, "Maraudon"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            collect(1, 17)
            e.state.now = e.state.now + 180
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            if reset then n.Tracker.ResetLifetime() end
            e.state.inInstance, e.state.instanceType = true, "party"
            e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            collect(1, 3)
            collect(2, 20)
            local c = n.BagActions.ScanJunk()
            eq(c.slot, 1)
            eq(#n.LootIdentity.Origin(c).parts, 2)
            eq(n.BagActions.DropJunk(c), true)
            e.FireEvent("BAG_UPDATE_DELAYED")
            local entry = n.Tracker.GetSortedItems()[1]
            eq(entry.count, 20)
            eq(entry.zoneCounts["inst:349"], nil)
            eq(entry.zoneCounts["inst:209"], 20)
            eq(n.Tracker.GetRunState().copper, 160000)
            eq(n.Tracker.GetLifetimeStats().gross, 160000)
            local total = 0
            for _, row in ipairs(n.db.session.recent) do
                eq(row.zone, "inst:209")
                total = total + row.qty
            end
            eq(total, 20)
        end
    end)

    test("A single vendor stack keeps the exact paid quantity per dungeon and across a stats reset", function()
        for _, mode in ipairs({ "all", "trim", "remove", "sorted", "sortedTrim" }) do
            local sorted = mode == "sorted" or mode == "sortedTrim"
            local e, n, b = setup(false)
            local price, t = 600000, n.Tracker
            e.Auctionator.API.v1.GetAuctionPriceByItemLink = function() return price end
            local meta = e.state.items[10002]
            meta.classID, meta.quality, meta.bindType = 7, 1, 0
            t.StartSession()
            for i = 1, 2 do
                e.state.inInstance, e.state.instanceType = true, "party"
                e.state.instanceID, e.state.instanceName = i == 1 and 349 or 329, i == 1 and "Maraudon" or "Stratholme"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                local slot = sorted and i or 1
                b[slot] = b[slot] or gear()
                b[slot].stackCount = i == 1 and 3 or (sorted and 2 or 5)
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, i == 1 and 3 or 2))
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.state.now = e.state.now + 180
                if i == 1 then
                    e.state.inInstance, e.state.instanceType = false, "none"
                    e.FireEvent("ZONE_CHANGED_NEW_AREA")
                    if mode == "trim" or mode == "sortedTrim" then t.ResetLifetime() end
                end
            end
            if sorted then
                b[1].stackCount, b[2] = 5, nil
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            if mode == "remove" then t.RemoveLifetimeZone("inst:349") end
            price = 5000
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), 1)
            e.FireEvent("MERCHANT_CLOSED")
            price = 900000
            e.FireEvent("AUCTION_HOUSE_CLOSED")
            eq(t.GetStats().gross, 40000, mode)
            eq(t.GetRunState().copper, 16000, mode)
            local both = mode == "all" or mode == "sorted"
            eq(t.GetLifetimeStats().gross, both and 40000 or 16000, mode)
            for _, zone in ipairs(t.GetLifetimeStats().zones) do
                if zone.name == "Maraudon" then eq(zone.total, both and 24000 or 0, mode)
                elseif zone.name == "Stratholme" then eq(zone.total, 16000, mode) end
            end
            eq(n.db.session.recent[1].totalValue, 16000)
            eq(n.db.session.recent[2].totalValue, 24000)
        end
    end)

    test("Loot bursts share one bag snapshot across identity, DE, openables, junk and consumables without stale-gap blindness", function()
        for _, bagsFirst in ipairs({ false, true }) do
            local e, n = boot({ locale = "enUS", enchanter = true, skipWorld = true })
            local st = e.state
            e.Auctionator = { API = { v1 = {
                GetDisenchantPriceByItemLink = function() return 25000 end,
                GetAuctionPriceByItemLink = function() return 3000 end,
            } } }
            st.bags[0] = { slots = 20, bagType = 0, items = {} }
            for bag = 1, 4 do
                st.bags[bag] = { slots = 16, bagType = 0, items = {} }
                for slot = 1, 16 do
                    local id = 20000 + bag * 100 + slot
                    local l = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Old %d]|h|r"):format(id, id)
                    local isPot = (bag == 1 and slot == 1)
                    st.items[id] = { id = id, name = "Old " .. id, link = l, quality = 1, sellPrice = 225,
                        classID = isPot and 0 or 7 }
                    st.bags[bag].items[slot] = { itemID = id, stackCount = isPot and 5 or 1, hyperlink = l, isBound = false }
                end
            end
            st.inInstance, st.instanceType, st.instanceID, st.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            n.db.prices.deductConsumables = true
            n.HUD.SetShown(true)
            n.Tracker.StartSession()

            local reads, origGet = 0, e.C_Container.GetContainerItemInfo
            e.C_Container.GetContainerItemInfo = function(...)
                reads = reads + 1
                return origGet(...)
            end
            local function drainTimers(first)
                local i = first
                while i <= #st.timers do
                    assert(i - first < 100, "unexpected retry loop")
                    if st.timers[i].delay <= 1 then st.timers[i].cb() end
                    i = i + 1
                end
            end

            -- Burst 1: 10 mixed drops including 3 DE gear, 1 clam (7973) and grey junk.
            local items = st.bags[0].items
            st.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clam, icon = 134433, quality = 1, sellPrice = 46, classID = 15 }
            local firstT = #st.timers + 1
            for i = 1, 10 do
                if i == 8 then
                    items[i] = { itemID = 7973, stackCount = 1, hyperlink = clam, hasLoot = true, iconFileID = 134433 }
                else
                    local id = 31000 + i
                    local q = i == 1 and 3 or (i <= 3 and 2 or (i <= 7 and 1 or 0))
                    local l = ("|cnIQ%d:|Hitem:%d::::::::60:::::::|h[Drop %d]|h|r"):format(q, id, i)
                    st.items[id] = { id = id, name = "Drop " .. i, link = l, quality = q, itemLevel = 60,
                        icon = 132535, sellPrice = i <= 3 and 8000 or 100, bindType = i == 1 and 1 or (i <= 3 and 2 or 0),
                        classID = i <= 3 and 4 or (i <= 5 and 7 or (i <= 7 and 0 or 15)) }
                    items[i] = { itemID = id, stackCount = 1, hyperlink = l, isBound = i == 1 }
                end
            end
            if bagsFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
            for i = 1, 10 do e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(items[i].hyperlink)) end
            if not bagsFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
            drainTimers(firstT)
            eq(#n.Disenchant.GetQueue(), 3, "burst 1 DE queue")
            assert(reads <= 92, ("burst 1 too many slot reads (%s): %d"):format(tostring(bagsFirst), reads))
            n.db.hud.showDisenchant = false
            local openAct = n.BagActions.GetHudAction()
            eq(openAct and openAct.kind, "open", "burst 1 openables surfaced")
            eq(openAct and openAct.item and openAct.item.id, 7973, "burst 1 clam identified")
            n.db.hud.showDisenchant = true

            -- Burst 2 with non-empty session + low bags (<= 2 free triggers ScanJunk) + consumables on.
            for slot = 11, 18 do
                local id = 32000 + slot
                local l = ("|cff9d9d9d|Hitem:%d::::::::60:::::::|h[Junk %d]|h|r"):format(id, slot)
                st.items[id] = { id = id, name = "Junk " .. slot, link = l, quality = 0, sellPrice = 50 + slot, classID = 15 }
                items[slot] = { itemID = id, stackCount = 1, hyperlink = l }
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            reads = 0
            local secondT = #st.timers + 1
            local cheapLink = "|cff9d9d9d|Hitem:32999::::::::60:::::::|h[Tiny Pebble]|h|r"
            st.items[32999] = { id = 32999, name = "Tiny Pebble", link = cheapLink, quality = 0, sellPrice = 5, classID = 15 }
            items[19] = { itemID = 32999, stackCount = 1, hyperlink = cheapLink }
            if bagsFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(cheapLink))
            if not bagsFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
            drainTimers(secondT)
            eq(n.Tracker.GetFreeBagSlots(), 1, "low bags active in burst 2")
            local act = n.BagActions.GetHudAction()
            eq(act and act.kind, "junk", "low bags surfaces cheapest grey junk")
            eq(act and act.item and act.item.id, 32999, "cheapest grey found via shared snapshot")
            assert(reads <= 90, ("burst 2 too many slot reads (%s): %d"):format(tostring(bagsFirst), reads))

            -- PRICES_UPDATED with closed merchant checks only the 3 DE candidates (0 full-bag scans for openables/junk),
            -- and unrelated item-load events schedule 0 timers and read 0 bag slots.
            reads = 0
            local beforeTimers = #st.timers
            n.Emit("PRICES_UPDATED")
            eq(reads, 3, "PRICES_UPDATED closed merchant checks only the 3 DE slots")
            reads = 0
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 99999, true)
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 99998, true)
            eq(reads, 0, "unrelated item-load spam performs 0 bag reads")
            eq(#st.timers, beforeTimers, "unrelated item-load spam schedules 0 timers")

            -- Approved item-load event (clam 7973) still triggers recovery cleanly.
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 7973, true)
            assert(#st.timers > beforeTimers, "approved item-load event still schedules recovery")

            -- Gap safety: if any slot has a missing GUID gap, IsSnapshotFresh is false
            -- so ScanJunk & scanConsumables fall back to live reads and never miss a grey item.
            local gapLink = "|cff9d9d9d|Hitem:33000::::::::60:::::::|h[Broken Shard]|h|r"
            st.items[33000] = { id = 33000, name = "Broken Shard", link = gapLink, quality = 0, sellPrice = 1, classID = 15 }
            items[20] = { itemID = 33000, stackCount = 1, hyperlink = gapLink }
            st.bags[2].items[1].guid = false
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.BagActions.GetHudAction().item.id, 33000, "gap fallback still finds cheapest grey")
        end
    end)

    test("Duplicate gear copies deduplicate per-scan AH probes while recording quote evidence on every GUID", function()
        local e, n, b = setup(true)
        local ahCalls, deCalls = 0, 0
        local ahPrice, dePrice = 3000, 25000
        e.Auctionator.API.v1 = {
            GetAuctionPriceByItemLink = function() ahCalls = ahCalls + 1; return ahPrice end,
            GetDisenchantPriceByItemLink = function() deCalls = deCalls + 1; return dePrice end,
            IsAuctionDataExactByItemLink = function(_, l) return l == link end,
        }
        n.Tracker.StartSession()
        b[1], b[2] = gear(), gear()
        receipt(e)
        receipt(e)
        e.FireEvent("BAG_UPDATE_DELAYED")

        ahCalls, deCalls = 0, 0
        local q = n.Disenchant.Scan(true)
        eq(#q, 2, "both identical copies queued for DE")
        eq(ahCalls, 1, "DE.Scan(true) queries AH once per unique link")
        eq(deCalls, 1, "DE.Scan(true) queries DE once per unique link")
        local owner = n.CharKey()
        local ledger = n.db.session.lootGuids[owner]
        eq(ledger[q[1].guid].hadQuote, true, "first copy recorded hadQuote")
        eq(ledger[q[2].guid].hadQuote, true, "second copy recorded hadQuote")
        eq(ledger[q[1].guid].hadDE, true, "first copy recorded hadDE")
        eq(ledger[q[2].guid].hadDE, true, "second copy recorded hadDE")

        -- Subsequent AH outage: both copies remain protected because both GUIDs recorded evidence.
        ahPrice, dePrice = nil, nil
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0, "both copies protected after AH outage")
        e.FireEvent("MERCHANT_CLOSED")

        -- Merchant scan with two sellable copies (vendor 8000 > AH 3000, DE disabled/lower) also deduplicates AH probes.
        ahPrice, dePrice = 3000, 1000
        ahCalls, deCalls = 0, 0
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 2, "both vendor-better copies queued at merchant")
        eq(ahCalls, 1, "ScanMerchant queries AH once per unique link")
        e.FireEvent("MERCHANT_CLOSED")
    end)

    test("Incremental session item totals match full recompute and vendor-override fast path preserves suffix rules", function()
        local e, n, b = setup(false)
        local ahLink = "|cffffffff|Hitem:40001::::::::60:::::::|h[Silk Cloth]|h|r"
        local grayLink = "|cff9d9d9d|Hitem:40002::::::::60:::::::|h[Cracked Fang]|h|r"
        local baseGear = "|cff1eff00|Hitem:10002::::::::60:::::::|h[Boots]|h|r"
        e.state.items[40001] = { id = 40001, name = "Silk Cloth", link = ahLink, quality = 1, icon = 132892, sellPrice = 150, bindType = 0, classID = 7 }
        e.state.items[40002] = { id = 40002, name = "Cracked Fang", link = grayLink, quality = 0, icon = 132892, sellPrice = 75, bindType = 0, classID = 15 }
        e.Auctionator.API.v1 = {
            GetAuctionPriceByItemLink = function(_, l)
                if l == ahLink then return 5000 end
                if l == baseGear or l == link then return 22000 end
            end,
            IsAuctionDataExactByItemLink = function() return true end,
        }
        -- Legacy numeric override on 10002 applies ONLY to suffix-free baseGear, NOT suffix variant `link`.
        n.db.prices.vendorOverrides = { [10002] = true }
        eq(n.Prices.IsVendorOverride(10002, n.Tracker.ItemKey(baseGear, 10002)), true, "numeric override matches base item")
        eq(n.Prices.IsVendorOverride(10002, n.Tracker.ItemKey(link, 10002)), false, "numeric override does not leak to suffix variant")
        eq(n.Prices.IsVendorOverride(40001, n.Tracker.ItemKey(ahLink, 40001)), false, "fast path rejects unrelated item")

        n.db.prices.minQuality = 1
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(ahLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(ahLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(grayLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(baseGear))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        b[1] = { itemID = 40001, stackCount = 2, hyperlink = ahLink }
        b[2] = { itemID = 40002, stackCount = 1, hyperlink = grayLink }
        b[3] = { itemID = 10002, stackCount = 1, hyperlink = baseGear }
        b[4] = gear()
        e.FireEvent("BAG_UPDATE_DELAYED")

        local s = n.db.session
        local incV, incA, incI, incP = s.vendorCopper, s.ahEstCopper, s.itemCopper, s.pendingCount
        n.Tracker.RevalueAllItems()
        eq(incV, s.vendorCopper, "incremental vendorCopper matches full recompute")
        eq(incA, s.ahEstCopper, "incremental ahEstCopper matches full recompute")
        eq(incI, s.itemCopper, "incremental itemCopper matches full recompute")
        eq(incP, s.pendingCount, "incremental pendingCount matches full recompute")
        eq(s.vendorCopper, 8000, "only overridden baseGear counted in vendorCopper (gray filtered)")
        eq(s.ahEstCopper, 30400, "2x Silk Cloth + suffix Boots counted in ahEstCopper (after 5% AH cut)")
    end)

    test("Merchant tooltip hides batch tag while awaiting sale, skips rescan and scopes SellBatch", function()
        for _, total in ipairs({ 4, 14 }) do
            local e, n, b = setup(false)
            n.Tracker.StartSession()
            for slot = 1, total do
                b[slot] = gear()
                receipt(e)
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.MerchantFrame:Show()
            e.FireEvent("MERCHANT_SHOW")
            local btn = e.HIVEFarmMerchantSellBtn
            local wantTag = total > 12 and "12 / 14" or "4×"
            n.BagActions.ShowMerchantTooltip(btn)
            local beforeTip = table.concat(e.GameTooltip.lines, "\n")
            assert(beforeTip:find(wantTag, 1, true), "tag shown before click: " .. beforeTip)

            local scanFresh, scanCalls = nil, 0
            local origScan = n.BagActions.ScanMerchant
            n.BagActions.ScanMerchant = function(...)
                scanCalls = scanCalls + 1
                scanFresh = n.LootIdentity.IsSnapshotFresh()
                return origScan(...)
            end
            e.C_Container.UseContainerItem = function(_, slot) b[slot].isLocked = true end
            btn:Click()
            eq(scanFresh, true, "SellBatch runs ScanMerchant inside ID.WithBagScan")
            eq(scanCalls, 1, "RefreshMerchantButton skips ScanMerchant while awaitingSale is active")

            n.BagActions.ShowMerchantTooltip(btn)
            local waitTip = table.concat(e.GameTooltip.lines, "\n")
            assert(waitTip:find(n.L.MERCHANT_PENDING, 1, true), "pending text shown: " .. waitTip)
            assert(not waitTip:find(wantTag, 1, true), "batch tag hidden while awaiting sale: " .. waitTip)

            scanCalls = 0
            n.BagActions.RefreshMerchantButton()
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(scanCalls, 0, "still skips ScanMerchant while awaitingSale holds")

            for slot = 1, math.min(total, 12) do b[slot] = nil end
            e.state.money = e.state.money + math.min(total, 12) * 8000
            e.FireEvent("BAG_UPDATE_DELAYED")
            assert(scanCalls > 0, "rescans once awaitingSale clears")
            eq(#n.BagActions.GetMerchantQueue(), math.max(0, total - 12), "MAX_SELL_BATCH remains 12")
        end
    end)
end
