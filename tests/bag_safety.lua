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
        e.Auctionator = { API = { v1 = { GetDisenchantPriceByItemLink = function() return 25000 end } } }
        e.state.bags[0] = { slots = 16, bagType = 0, items = initial or {} }
        e.FireEvent("PLAYER_ENTERING_WORLD")
        n.HUD.SetShown(true)
        return e, n, e.state.bags[0].items, e.HIVEFarmHUDDisenchantBtn
    end
    local function receipt(e)
        e.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. link .. ".")
    end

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

    test("Disenchant requires consumption and success, freezes in town and ignores interrupted casts", function()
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
            eq(n.Tracker.GetStats().itemCopper, (mode == "town" or mode == "interrupted") and 8000 or 0, mode)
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
                eq(t.GetRunState().copper, 8000)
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
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(button.label:GetText(), "10 sold")
        for slot = 11, 12 do b[slot].isLocked = false end
        e.FireEvent("ITEM_UNLOCKED", 0, 11)
        e.FireEvent("ITEM_UNLOCKED", 0, 12)
        for _, timer in ipairs(e.state.timers) do if timer.delay == 0 then timer.cb() end end
        eq(button.label:GetText(), "Sell next batch")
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
        eq(junk.label:GetText(), n.L.JUNK_CONFIRM)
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
end
