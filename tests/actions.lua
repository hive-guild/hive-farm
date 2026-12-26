-- Loot must count once and only the intended item may be sold or worn, also
-- when the player uses the spellbook, presses New early or swaps weapons.
return function(test, eq, boot, registerSulthrazeItems)
    local function item(e, id, t)
        t.id, t.icon = id, 132535
        t.link = ("|cnIQ%d:|Hitem:%d::::::::60:::::::|h[%s]|h|r"):format(t.quality, id, t.name)
        e.state.items[id] = t
        return t.link
    end

    local function dungeon(e, n)
        e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        n.Tracker.StartSession()
    end

    local function enchanter()
        local e, n = boot({ locale = "enUS", enchanter = true })
        e.Auctionator = { API = { v1 = {
            GetAuctionPriceByItemLink = function(_, l) return l:find("Hitem:30001:") and 12000 or l:find("Hitem:16204:") and 15000 or nil end,
            GetAuctionPriceByItemID = function(_, id) return id == 16204 and 15000 or nil end,
        } } }
        n.Prices.InvalidateCache()
        local helm = item(e, 30001, { name = "Green Helm", quality = 2, itemLevel = 60, sellPrice = 8000, bindType = 2, classID = 4 })
        local dust = item(e, 16204, { name = "Illusion Dust", quality = 1, sellPrice = 0, bindType = 0, classID = 7 })
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        return e, n, helm, dust
    end

    local function bag(e, slot, id, link, guid, count)
        e.state.bags[0].items[slot] = link and { itemID = id, stackCount = count or 1, hyperlink = link,
            quality = e.state.items[id].quality, isBound = false, guid = guid } or nil
    end

    -- Spellbook cast on the item in `slot`. The three results can arrive in any order.
    local function disenchantByHand(e, slot, dust, order)
        e.state.now = e.state.now + 10
        e.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 13262)
        e.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-1", 13262)
        e.state.now = e.state.now + 3
        local steps = {
            lock = function() e.FireEvent("BAG_UPDATE_DELAYED") end,
            cast = function() e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 13262) end,
            chat = function() e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(dust, 2)) end,
            bags = function()
                bag(e, slot)
                bag(e, 9, 16204, dust, "Item-Dust", 2)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end,
        }
        for _, name in ipairs(order) do steps[name]() end
    end

    local function rows(n)
        local out = {}
        for _, row in ipairs(n.Tracker.GetSortedItems()) do out[row.id] = row.count end
        return out
    end

    test("Disenchanting a drop from the spellbook replaces it with its materials, like the button", function()
        for _, order in ipairs({ { "cast", "chat", "bags" }, { "cast", "bags", "chat" }, { "chat", "cast", "bags" } }) do
            local e, n, helm, dust = enchanter()
            dungeon(e, n)
            bag(e, 1, 30001, helm, "Item-Helm")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().gross, 11400)
            disenchantByHand(e, 1, dust, order)
            eq(rows(n)[30001], nil, table.concat(order, " "))
            eq(rows(n)[16204], 2, table.concat(order, " "))
            eq(n.Tracker.GetStats().gross, 28500, "materials only, not helm plus materials")
        end
    end)

    test("Materials from the player's own older gear are not loot, later dust from a mob is", function()
        local e, n, helm, dust = enchanter()
        bag(e, 1, 30001, helm, "Item-Old")
        dungeon(e, n)
        e.FireEvent("BAG_UPDATE_DELAYED")
        disenchantByHand(e, 1, dust, { "cast", "chat", "bags" })
        eq(n.Tracker.GetStats().gross, 0)
        e.state.now = e.state.now + 10
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(dust))
        eq(rows(n)[16204], 1)
    end)

    test("Disenchanting one item after the other counts every drop once and never older gear", function()
        for _, case in ipairs({ { "old", "old", 0 }, { "old", "drop", 2 }, { "drop", "old", 2 }, { "drop", "drop", 4 } }) do
            for _, pause in ipairs({ 0, 1, 2, 5 }) do
                local e, n, helm, dust = enchanter()
                local label = case[1] .. " then " .. case[2] .. ", " .. pause .. "s"
                for i = 1, 2 do
                    if case[i] == "old" then bag(e, i, 30001, helm, "Item-" .. i) end
                end
                dungeon(e, n)
                e.FireEvent("BAG_UPDATE_DELAYED")
                for i = 1, 2 do
                    if case[i] == "drop" then
                        bag(e, i, 30001, helm, "Item-" .. i)
                        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
                        e.FireEvent("BAG_UPDATE_DELAYED")
                    end
                end
                e.state.now = e.state.now + 10
                for i = 1, 2 do
                    local cast = "Cast-" .. i
                    e.FireEvent("UNIT_SPELLCAST_SENT", "player", "", cast, 13262)
                    e.FireEvent("UNIT_SPELLCAST_START", "player", cast, 13262)
                    e.state.now = e.state.now + 3
                    e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", cast, 13262)
                    e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(dust, 2))
                    bag(e, i)
                    bag(e, 9, 16204, dust, "Item-Dust", 2 * i)
                    e.FireEvent("BAG_UPDATE_DELAYED")
                    e.state.now = e.state.now + pause
                end
                eq(rows(n)[30001], nil, label)
                eq(rows(n)[16204] or 0, case[3], label)
                eq(n.Tracker.GetStats().gross, case[3] * 14250, label)
            end
        end
    end)

    test("The HUD button still works right after older gear was disenchanted from the spellbook", function()
        local e, n, helm, dust = enchanter()
        n.HUD.SetShown(true)
        bag(e, 1, 30001, helm, "Item-Old")
        dungeon(e, n)
        bag(e, 2, 30001, helm, "Item-Drop")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
        e.FireEvent("BAG_UPDATE_DELAYED")
        disenchantByHand(e, 1, dust, { "cast", "chat", "bags" })
        n.HUD.Refresh()
        local button = e.HIVEFarmHUDDisenchantBtn
        button._scripts.PreClick(button, "LeftButton")
        eq(button._cancelClick, nil)
        e.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", 13262)
        e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 13262)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(dust, 2))
        bag(e, 2)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(rows(n)[30001], nil)
        eq(rows(n)[16204], 2)
    end)

    test("An interrupted spellbook cast keeps the drop and does not swallow the next loot", function()
        local e, n, helm, dust = enchanter()
        dungeon(e, n)
        bag(e, 1, 30001, helm, "Item-Helm")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 13262)
        e.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-1", 13262)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(dust))
        eq(rows(n)[30001], 1)
        eq(rows(n)[16204], 1)
    end)

    test("A bag change in combat asks for no new auction prices, the end of combat does", function()
        local e, n, helm = enchanter()
        dungeon(e, n)
        bag(e, 1, 30001, helm, "Item-Helm")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 1)
        local calls, original = 0, e.Auctionator.API.v1.GetAuctionPriceByItemLink
        e.Auctionator.API.v1.GetAuctionPriceByItemLink = function(...) calls = calls + 1; return original(...) end
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        for _ = 1, 5 do e.FireEvent("BAG_UPDATE_DELAYED") end
        eq(calls, 0)
        eq(#n.Disenchant.GetQueue(), 1)
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        assert(calls > 0)
    end)

    test("An old helm disenchanted by hand cannot claim the sale of an identical drop", function()
        local function check(order, target, atMerchant)
            local e, n, helm, dust = enchanter()
            bag(e, 1, 30001, helm, "Item-Old")
            dungeon(e, n)
            bag(e, 2, 30001, helm, "Item-Drop")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
            e.FireEvent("BAG_UPDATE_DELAYED")
            if atMerchant then e.FireEvent("MERCHANT_SHOW") end
            disenchantByHand(e, target, dust, order)
            e.state.now = e.state.now + 1
            if not atMerchant then e.FireEvent("MERCHANT_SHOW") end
            e.C_Container.UseContainerItem(0, 3 - target)
            if atMerchant then e.FireEvent("PLAYER_MONEY") end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_UPDATE")
            if not atMerchant then e.FireEvent("PLAYER_MONEY") end
            eq(#e.state.buyback, 1)
            eq(n.Tracker.GetStats().receivedCopper, target == 1 and 8000 or 0, table.concat(order, " "))
            eq(rows(n)[16204] or 0, target == 1 and 0 or 2)
            eq(n.Tracker.GetStats().gross, target == 1 and 8000 or 28500)
        end
        for _, order in ipairs({ { "cast", "chat", "bags" }, { "bags", "chat", "cast" }, { "cast", "bags", "chat" },
            { "chat", "bags", "cast" }, { "bags", "cast", "chat" }, { "chat", "cast", "bags" }, { "lock", "cast", "chat", "bags" } }) do
            for _, target in ipairs({ 1, 2 }) do
                check(order, target, false)
                check(order, target, true)
            end
        end
    end)

    test("A failed combat driver leaves no secure action until a successful sync", function()
        for _, failure in ipairs({ "error", "false", "absent" }) do
            local e, n, helm = enchanter()
            local register = e.RegisterStateDriver
            e.state.driverFailure = failure
            if failure == "absent" then e.RegisterStateDriver = nil end
            n.HUD.SetShown(true)
            dungeon(e, n)
            bag(e, 2, 30001, helm, "Item-Drop")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(helm))
            e.FireEvent("BAG_UPDATE_DELAYED")
            local btn = e.HIVEFarmHUDDisenchantBtn
            eq(btn:IsShown(), false, failure)
            assert(not btn._driverRegistered and not btn._target and not e.state.stateDrivers[btn])
            for _, attr in ipairs({ "type1", "spell1", "macrotext1", "target-bag1", "target-slot1" }) do
                eq(btn:GetAttribute(attr), nil, attr)
            end
            e.state.combat = true
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.driverFailure, e.RegisterStateDriver = nil, register
            n.HUD.Refresh()
            eq(btn:IsShown(), false)
            e.state.combat = false
            e.FireEvent("PLAYER_REGEN_ENABLED")
            n.HUD.Refresh()
            assert(btn._driverRegistered and e.state.stateDrivers[btn])
            eq(btn:IsShown(), true)
            eq(btn:GetAttribute("spell1"), 13262)
            eq(#e.state.secureClicks, 0)
        end
    end)

    local function swords()
        local e, n = boot({ locale = "enUS", class = "WARRIOR", level = 60, enchanter = true })
        n.HUD.SetShown(true)
        registerSulthrazeItems(e)
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        dungeon(e, n)
        return e, n
    end

    local function sword(e, slot, id)
        local link = e.state.items[id].link
        bag(e, slot, id, link, "Sword-" .. slot)
        e.state.bags[0].items[slot].isBound = true
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        e.FireEvent("BAG_UPDATE_DELAYED")
    end

    local function prices(e, n, sang, jang)
        local values = { [9379] = sang, [11086] = jang or sang }
        e.Auctionator = { API = { v1 = { GetDisenchantPriceByItemLink = function(_, link)
            return values[tonumber(link:match("Hitem:(%d+)"))]
        end } } }
        n.Prices.InvalidateCache()
        return values
    end

    test("New preserves the pair even when just one sword qualified for sale", function()
        local e, n = swords()
        prices(e, n, 29500)
        sword(e, 1, 9379)
        sword(e, 2, 11086)
        eq(n.BagActions.GetHudAction().item.gain, 7086)
        eq(#n.BagActions.ScanMerchant(), 0)
        n.Tracker.NewSession()
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 0)
        eq(#n.BagActions.GetMerchantQueue(), 0)
        eq(#n.Disenchant.GetQueue(), 0)
        eq(n.BagActions.ScanCombine(), nil)
    end)

    test("A saved sword protects the next drop from disenchanting without arming a combine", function()
        local e, n = swords()
        sword(e, 1, 9379)
        n.Tracker.NewSession()
        prices(e, n, 32000)
        sword(e, 2, 11086)
        eq(#n.BagActions.ScanMerchant(), 0)
        e.HIVEFarmHUDDisenchantBtn:Click()
        eq(#e.state.secureClicks, 0)
        eq(#n.Disenchant.GetQueue(), 0)
        eq(n.BagActions.ScanCombine(), nil)
    end)

    test("A disenchant click rechecks the previous session's sword price", function()
        local e, n = swords()
        sword(e, 1, 9379)
        n.Tracker.NewSession()
        local values = prices(e, n, 49000, 32000)
        sword(e, 2, 11086)
        eq(n.Disenchant.GetQueue()[1].guid, "Sword-2")
        values[9379] = 29000
        e.HIVEFarmHUDDisenchantBtn:Click()
        eq(#e.state.secureClicks, 0)
        eq(#n.Disenchant.GetQueue(), 0)
    end)

    test("Saved sword checks survive reload and never follow a different character or replacement", function()
        for _, mode in ipairs({ "reload", "alt", "replacement", "old copy", "duplicate" }) do
            local e, n = swords()
            prices(e, n, 29500)
            sword(e, 1, 9379)
            sword(e, 2, 11086)
            n.Tracker.NewSession()
            e.FireEvent("PLAYER_LOGOUT")
            local f, m = boot({ savedDB = n.db, skipWorld = true, class = "WARRIOR", level = 60,
                charName = mode == "alt" and "Other" or nil, enchanter = true, now = e.state.now + 3 })
            registerSulthrazeItems(f)
            prices(f, m, 29500)
            f.state.bags[0] = e.state.bags[0]
            local items = f.state.bags[0].items
            if mode == "replacement" then items[2].guid = "Replacement" end
            if mode == "old copy" or mode == "duplicate" then
                bag(f, 3, 11086, items[2].hyperlink, mode == "duplicate" and items[2].guid or "Old")
                items[3].isBound = true
                items[2], items[3] = items[3], items[2]
            end
            f.FireEvent("PLAYER_ENTERING_WORLD")
            f.state.now = f.state.now + 3
            for _, timer in ipairs(f.state.timers) do if timer.delay == 1 then timer.cb() end end
            f.FireEvent("BAG_UPDATE_DELAYED")
            eq(m.BagActions.ScanCombine(), nil, mode)
            eq(#m.Disenchant.GetQueue(), 0, mode)
            f.FireEvent("MERCHANT_SHOW")
            eq(#m.BagActions.GetMerchantQueue(), 0, mode)
            f.state.items[9372].sellPrice = 1
            prices(f, m, 1000)
            local queue = m.BagActions.ScanMerchant()
            eq(#queue, (mode == "reload" or mode == "old copy") and 1 or 0, mode)
            if queue[1] then eq(queue[1].guid, "Sword-2", mode) end
        end
    end)

    test("A saved partner is checked at the merchant click and a sell rule can be withdrawn", function()
        local e, n = swords()
        sword(e, 1, 9379)
        sword(e, 2, 11086)
        n.Tracker.NewSession()
        local values = prices(e, n, 50000, 1000)
        e.FireEvent("MERCHANT_SHOW")
        eq(n.BagActions.GetMerchantQueue()[1].guid, "Sword-2")
        values[9379] = 29000
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 0)
        local key = n.Tracker.ItemKey(e.state.items[11086].link, 11086)
        eq(n.Prices.ToggleVendorOverride(11086, key), true)
        eq(n.BagActions.ScanMerchant()[1].guid, "Sword-2")
        eq(n.Prices.ToggleVendorOverride(11086, key), false)
        eq(#n.BagActions.ScanMerchant(), 0)
        prices(e, n, 1000)
        eq(#n.BagActions.ScanMerchant(), 0)
    end)

    test("A split pair waits through missing prices and bag moves, then releases only the fresh drop", function()
        local e, n = swords()
        sword(e, 1, 9379)
        n.Tracker.NewSession()
        local values = prices(e, n, 49000, 32000)
        sword(e, 2, 11086)
        local items = e.state.bags[0].items
        items[4], items[1] = items[1], nil
        e.HIVEFarmHUDDisenchantBtn:Click()
        eq(#e.state.secureClicks, 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Disenchant.GetQueue()[1].guid, "Sword-2")
        values[9379] = nil
        eq(#n.Disenchant.Scan(true), 0)
        values[9379] = 32000
        eq(#n.Disenchant.Scan(true), 0)
        n.BagActions.SkipCombine(9372)
        eq(n.Disenchant.GetQueue()[1].guid, "Sword-2")
        eq(n.BagActions.ScanCombine(), nil)
        e.HIVEFarmHUDDisenchantBtn:Click()
        eq(#e.state.secureClicks, 1)
        eq(e.state.secureClicks[1].slot, 2)
    end)

    test("Saved swords still use live values when New leaves the session idle", function()
        local e, n = swords()
        sword(e, 1, 9379)
        sword(e, 2, 11086)
        n.Tracker.ResetSession(false)
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.ScanMerchant(), 0)
        e.state.items[9372].sellPrice = 1
        n.Prices.InvalidateCache()
        eq(#n.BagActions.ScanMerchant(), 2)
        local items = e.state.bags[0].items
        items[3] = items[2]
        eq(#n.BagActions.ScanMerchant(), 0, "a GUID in two slots is ambiguous")
    end)

    test("A second slot cannot authorize a disenchant before the bag event", function()
        local e, n = swords()
        sword(e, 1, 9379)
        n.Tracker.NewSession()
        local values = prices(e, n, 49000, 32000)
        sword(e, 2, 11086)
        local items = e.state.bags[0].items
        items[3] = items[2]
        e.HIVEFarmHUDDisenchantBtn:Click()
        eq(#e.state.secureClicks, 0)
        items[3], values[9379] = nil, 32000
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.Disenchant.GetQueue(), 0)
        items[1] = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.Disenchant.GetQueue()[1].guid, "Sword-2")
    end)

    test("A temporary GUID gap before or after New never releases the partner", function()
        for _, when in ipairs({ "before", "after" }) do
            local e, n = swords()
            prices(e, n, 29500)
            sword(e, 1, 9379)
            local items = e.state.bags[0].items
            if when == "before" then
                sword(e, 2, 11086)
                items[1].guid = false
                n.Tracker.NewSession()
            else
                n.Tracker.NewSession()
                prices(e, n, 32000)
                sword(e, 2, 11086)
                items[1].guid = false
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            items[1].guid = "Sword-1"
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.Scan(true), 0, when)
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 0, when)
        end
    end)

    test("A GUID gap while Ready keeps the pair until a confirmed removal", function()
        local e, n = swords()
        prices(e, n, 29500)
        sword(e, 1, 9379)
        sword(e, 2, 11086)
        e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.zoneName = false, "none", 0, "Tanaris"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        n.Tracker.NewSession()
        eq(n.Tracker.HasSessionContext(), false)
        local items = e.state.bags[0].items
        items[1].guid = false
        e.FireEvent("BAG_UPDATE_DELAYED")
        items[1].guid = "Sword-1"
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 0)
        items[1] = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.ScanMerchant()[1].guid, "Sword-2")
    end)

    test("Wearing either saved sword can only revoke its sale, even through a missing equipment GUID", function()
        for _, slot in ipairs({ 2, 1 }) do
            for _, gap in ipairs({ "bagsFirst", "gearFirst", "none" }) do
                local e, n = swords()
                local ids = { 9379, 11086 }
                sword(e, slot, ids[slot])
                n.Tracker.NewSession()
                prices(e, n, 32000)
                sword(e, 3 - slot, ids[3 - slot])
                local items = e.state.bags[0].items
                local function update()
                    e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
                    e.FireEvent("BAG_UPDATE_DELAYED")
                end
                local worn = items[slot]
                e.state.equipment[16], items[slot] = worn, nil
                if gap ~= "none" then
                    worn.guid = false
                    if gap == "bagsFirst" then e.FireEvent("BAG_UPDATE_DELAYED") end
                    update()
                end
                worn.guid = "Sword-" .. slot
                update()
                items[slot], e.state.equipment[16] = worn, nil
                update()
                e.HIVEFarmHUDDisenchantBtn:Click()
                eq(#e.state.secureClicks, 0, "saved " .. ids[slot])
                eq(#n.Disenchant.GetQueue(), 0)
                eq(n.BagActions.ScanCombine(), nil)
                prices(e, n, 1000)
                e.state.items[9372].sellPrice = 1
                e.FireEvent("MERCHANT_SHOW")
                local queue = n.BagActions.GetMerchantQueue()
                eq(#queue, 1)
                eq(queue[1].guid, "Sword-" .. (3 - slot))
            end
        end
    end)

    test("A bag event before the equipment event cannot release an idle pair", function()
        local e, n = swords()
        prices(e, n, 29500)
        sword(e, 1, 9379)
        sword(e, 2, 11086)
        n.Tracker.ResetSession(false)
        local items = e.state.bags[0].items
        local worn = items[1]
        e.state.equipment[17], items[1], worn.guid = worn, nil, false
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17)
        worn.guid = "Sword-1"
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17)
        items[1], e.state.equipment[17] = worn, nil
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 0)
    end)

    test("New during the equip cooldown protects the pair without renewing a sale for the worn sword", function()
        local e, n = swords()
        sword(e, 1, 9379)
        sword(e, 2, 11086)
        local items = e.state.bags[0].items
        e.state.equipment[16], items[2] = items[2], nil
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.NewSession()
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.ScanCombine(), nil)
        eq(#n.BagActions.ScanMerchant(), 0)
        items[2], e.state.equipment[16] = e.state.equipment[16], nil
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.BagActions.ScanMerchant(), 0)
        e.state.items[9372].sellPrice = 1
        n.Prices.InvalidateCache()
        local queue = n.BagActions.ScanMerchant()
        eq(#queue, 1)
        eq(queue[1].guid, "Sword-1")
    end)

    test("Both Zul'Farrak swords stay in the bags after New while combining pays more", function()
        local e, n = boot({ locale = "enUS", class = "WARRIOR", level = 60 })
        local sang, jang = registerSulthrazeItems(e)
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        dungeon(e, n)
        bag(e, 1, 9379, sang, "Item-S")
        bag(e, 2, 11086, jang, "Item-J")
        for i = 1, 2 do e.state.bags[0].items[i].isBound = true end
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(sang))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(jang))
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.ResetSession(true)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.BagActions.ScanMerchant(), 0)
        n.Tracker.ResetSession(true)
        eq(#n.BagActions.ScanMerchant(), 0, "a second New keeps holding them")
        local worth = e.state.items[9372].sellPrice
        e.state.items[9372].sellPrice = 1
        n.Prices.InvalidateCache()
        eq(#n.BagActions.ScanMerchant(), 2, "offered as soon as the finished sword is worth less")
        e.state.items[9372].sellPrice = worth
        n.Prices.InvalidateCache()
        bag(e, 2)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.BagActions.ScanMerchant(), 1, "a single sword has nothing to wait for")
    end)

    test("A sword saved from the last session waits for its partner from the next one, also before prices load", function()
        local e, n = boot({ locale = "enUS", class = "WARRIOR", level = 60 })
        local sang, jang = registerSulthrazeItems(e)
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        dungeon(e, n)
        local function loot(slot, id, link, guid)
            bag(e, slot, id, link, guid)
            e.state.bags[0].items[slot].isBound = true
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
            e.FireEvent("BAG_UPDATE_DELAYED")
        end
        loot(1, 9379, sang, "Item-S")
        n.Tracker.ResetSession(true)
        eq(#n.BagActions.ScanMerchant(), 1)
        loot(2, 11086, jang, "Item-J")
        eq(#n.BagActions.ScanMerchant(), 0)
        n.Tracker.ResetSession(true)
        local meta = n.Prices.GetItemMeta
        n.Prices.GetItemMeta = function(link, id) if id ~= 9372 then return meta(link, id) end end
        eq(#n.BagActions.ScanMerchant(), 0, "no price for the finished sword yet")
        n.Prices.GetItemMeta = meta
    end)

    test("The old off-hand never replaces a finished two-hander the player already wears", function()
        for _, swapped in ipairs({ true, false }) do
            local e, n = boot({ locale = "enUS", class = "WARRIOR", level = 60 })
            local sang, jang, sul = registerSulthrazeItems(e)
            local off = item(e, 5555, { name = "Old Off-hand", quality = 3, itemLevel = 40, sellPrice = 100, bindType = 1, classID = 2 })
            local main = item(e, 5556, { name = "Old Main-hand", quality = 3, itemLevel = 40, sellPrice = 100, bindType = 1, classID = 2 })
            local st = e.state
            local items = {}
            st.bags[0] = { slots = 16, bagType = 0, items = items }
            st.equipment[17] = { itemID = 5555, hyperlink = off, guid = "Item-off" }
            st.equipment[16] = { itemID = 5556, hyperlink = main, guid = "Item-main" }
            dungeon(e, n)
            local function drop(slot, id, link, guid)
                bag(e, slot, id, link, guid)
                items[slot].isBound = true
            end
            drop(1, 9379, sang, "Item-S")
            drop(2, 11086, jang, "Item-J")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(sang))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(jang))
            e.FireEvent("BAG_UPDATE_DELAYED")
            st.equipment[17] = items[2]
            drop(2, 5555, off, "Item-off")
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17)
            e.FireEvent("BAG_UPDATE_DELAYED")
            st.combat = true
            e.FireEvent("PLAYER_REGEN_DISABLED")
            st.now = st.now + 31
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "C-1", 11654)
            items[1], st.equipment[17] = nil, nil
            drop(3, 9372, sul, "Item-SUL")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(sul))
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if swapped then
                st.equipment[16] = items[3]
                drop(3, 5556, main, "Item-main")
                e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            local cursor, worn
            e.C_Container.PickupContainerItem = function(_, slot) cursor = items[slot] end
            e.CursorHasItem = function() return cursor ~= nil end
            e.EquipCursorItem = function(slot) worn = slot; cursor = nil end
            st.combat = false
            st.now = st.now + 5
            e.FireEvent("PLAYER_REGEN_ENABLED")
            eq(worn, not swapped and 17 or nil, swapped and "two-hander stays on" or "the usual off-hand returns")
        end
    end)

    test("An old two-hander never pushes out a shield picked up while waiting to combine", function()
        for _, shielded in ipairs({ true, false }) do
            local e, n = boot({ locale = "enUS", class = "WARRIOR", level = 60 })
            local sang, jang, sul = registerSulthrazeItems(e)
            local big = item(e, 5557, { name = "Old Two-hander", quality = 3, itemLevel = 40, sellPrice = 100, bindType = 1, classID = 2 })
            local shield = item(e, 5558, { name = "New Shield", quality = 3, itemLevel = 40, sellPrice = 100, bindType = 1, classID = 4 })
            local st = e.state
            local items = {}
            st.bags[0] = { slots = 16, bagType = 0, items = items }
            st.equipment[16] = { itemID = 5557, hyperlink = big, guid = "Item-2H" }
            local function drop(slot, id, link, guid)
                bag(e, slot, id, link, guid)
                items[slot].isBound = true
            end
            drop(5, 5558, shield, "Item-Shield")
            dungeon(e, n)
            drop(1, 9379, sang, "Item-S")
            drop(2, 11086, jang, "Item-J")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(sang))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(jang))
            e.FireEvent("BAG_UPDATE_DELAYED")
            st.equipment[16] = items[2]
            drop(2, 5557, big, "Item-2H")
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
            e.FireEvent("BAG_UPDATE_DELAYED")
            if shielded then
                st.equipment[17], items[5] = items[5], nil
                e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17)
                e.FireEvent("BAG_UPDATE_DELAYED")
            end
            local cursor, worn
            e.C_Container.PickupContainerItem = function(_, slot) cursor = items[slot] end
            e.CursorHasItem = function() return cursor ~= nil end
            e.EquipCursorItem = function(slot) worn = slot; cursor = nil end
            st.now = st.now + 31
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "C-1", 11654)
            items[1], st.equipment[16] = nil, nil
            drop(3, 9372, sul, "Item-SUL")
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(sul))
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(worn, not shielded and 16 or nil, shielded and "the shield stays on" or "the two-hander returns")
        end
    end)
end
