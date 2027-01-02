-- Cash received is a session receipt. Bag contents, price changes, purchases
-- and other changes to the wallet are deliberately separate.
return function(test, eq, boot)
    local link = "|cff9d9d9d|Hitem:4580::::::::60:::::::|h[Sabertooth Fang]|h|r"
    local other = "|cff9d9d9d|Hitem:4581::::::::60:::::::|h[Patch of Fine Fur]|h|r"
    local unit = 1234
    local function stack(guid, qty)
        return { guid = guid, itemID = 4580, stackCount = qty or 1, hyperlink = link, quality = 0 }
    end
    local function setup(opts)
        opts = opts or {}
        local e, n = boot({ locale = opts.locale or "enUS", buyback = opts.history, skipWorld = true })
        e.state.items[4580] = { id = 4580, name = "Sabertooth Fang", link = link,
            quality = 0, icon = 132892, sellPrice = unit, bindType = 0, classID = 15 }
        e.state.bags[0] = { slots = 16, bagType = 0, items = opts.initial or {} }
        e.FireEvent("PLAYER_ENTERING_WORLD")
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        return e, n, e.state.bags[0].items
    end
    local function loot(e, slot, qty)
        local item = stack("looted-" .. slot, qty)
        e.state.bags[0].items[slot] = item
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, item.stackCount))
        e.FireEvent("BAG_UPDATE_DELAYED")
        return item
    end
    local function buyback(e, qty, soldLink, price)
        local history = e.state.buyback
        if #history == 12 then table.remove(history, 1) end
        history[#history + 1] = { link = soldLink or link, price = price or qty * unit, qty = qty }
    end
    local function manual(e, slot, order)
        local bags = e.state.bags[0].items
        local qty = bags[slot].stackCount
        for event in (order or "bmp"):gmatch(".") do
            if event == "b" then
                bags[slot] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
            elseif event == "m" then
                buyback(e, qty)
                e.FireEvent("MERCHANT_UPDATE")
            else
                e.state.money = e.state.money + qty * unit
                e.FireEvent("PLAYER_MONEY")
            end
        end
    end
    local function check(n, raw, sales, unsold, excluded)
        local stats = n.Tracker.GetStats()
        eq(stats.rawCopper, raw, "looted coins")
        eq(stats.salesCopper, sales, "vendor income")
        eq(stats.receivedCopper, raw + sales, "received")
        eq(stats.unsoldCopper, unsold, "remaining loot")
        eq(stats.unvaluedSalesCopper, excluded or 0, "sales outside value")
        eq(stats.gross, raw + sales + unsold - (excluded or 0), "gross")
    end

    local function find(e, key)
        for _, f in ipairs(e.state.frames) do
            if f[key] then return f end
        end
        error("missing " .. key)
    end

    test("Both languages show exact coins in chat and tooltips, with bag warnings first", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = setup({ locale = locale })
            local de = locale == "deDE"
            eq(n.FormatCoins(0), "0g")
            eq(n.FormatCoins(5), "5c")
            eq(n.FormatCoins(103), "1s 03c")
            eq(n.FormatCoins(12345678), de and "1.234g 56s 78c" or "1,234g 56s 78c")
            e.FireEvent("CHAT_MSG_MONEY", de and "Ihr plündert 1 Gold, 2 Silber, 3 Kupfer." or "You loot 1 Gold, 2 Silver, 3 Copper.")
            loot(e, 1, 2)
            loot(e, 2)
            e.FireEvent("MERCHANT_SHOW")
            manual(e, 1)
            e.FireEvent("MERCHANT_CLOSED")
            check(n, 10203, 2468, 1234)
            n.HandleSlash("gold")
            local msg = table.concat(e.state.chat, " ")
            assert(msg:find(n.L.GOLD_SUMMARY:format("1g 26s 71c", "1g 02s 03c", "24s 68c"), 1, true))
            assert(msg:find(n.L.GOLD_UNSOLD .. " 12s 34c", 1, true))
            eq(#e.state.addonMessages, 0)
            local function tooltip(owner, expectProse)
                owner._scripts.OnEnter(owner)
                local tip = table.concat(e.GameTooltip.lines, " ")
                assert(tip:find(n.L.GOLD_RECEIVED, 1, true) and tip:find("1g 26s 71c", 1, true))
                assert(tip:find(n.L.GOLD_SALES, 1, true) and tip:find("24s 68c", 1, true))
                assert(tip:find(n.L.GOLD_COINS, 1, true) and tip:find("1g 02s 03c", 1, true))
                assert(tip:find(n.L.GOLD_UNSOLD, 1, true) and tip:find("12s 34c", 1, true))
                if expectProse then assert(tip:find(n.L.TIP_RECEIVED, 1, true)) end
                owner._scripts.OnLeave(owner)
            end
            local compact = find(e, "gphBlock")
            eq(compact.received, nil, "no fifth gold value in HUD split")
            n.db.hud.showSplit = true
            n.Emit("HUD_CHANGED")
            tooltip(compact.gphBlock, false)
            e.state.bags[0].slots = 6
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(compact.bagWarn:IsShown(), true)
            e.state.bags[0].slots = 16
            e.FireEvent("BAG_UPDATE_DELAYED")
            n.HUD.SetMode("micro")
            tooltip(find(e, "gphHit").gphHit, false)
            n.Window.Show("session")
            local box = find(e, "slotRows").kpis[3]
            eq(box.lbl:GetText(), de and "ERHALTEN" or "RECEIVED")
            eq(box:GetText(), "1g 26s")
            eq(box.val:GetText(), "1g", "gold stands out from the small coins")
            eq(find(e, "slotRows").kpis[2]:GetText(), "1g 39s")
            eq(box.sub:GetText(), n.L.KPI_RECEIVED_SUB)
            tooltip(box, true)
        end
    end)

    test("A missing quote cannot reprice a sold stack when the same dungeon resumes", function()
        local e, n = setup()
        local price
        e.TSM_API = { GetCustomPriceValue = function(src) if src == "DBMinBuyout" then return price end end }
        assert(n.Tracker.SetItemRule("item:4580:0", 4580, "market", nil, false, link))
        local function portal(inside)
            e.state.inInstance, e.state.instanceType = inside, inside and "party" or "none"
            e.state.instanceID, e.state.instanceName = inside and 349 or 0, inside and "Maraudon" or ""
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
        end
        portal(true)
        loot(e, 1, 2)
        e.state.now = e.state.now + 180
        portal(false)
        assert(n.db.runHistory[1].missing)
        e.FireEvent("MERCHANT_SHOW")
        manual(e, 1)
        e.FireEvent("MERCHANT_CLOSED")
        check(n, 0, 2 * unit, 0)
        portal(true)
        price = 100000
        loot(e, 2)
        check(n, 0, 2 * unit, 95000)
        e.state.now = e.state.now + 180
        portal(false)
        eq(n.db.runHistory[1].copper, 2 * unit + 95000)
        eq(n.db.runHistory[1].confirmed, 2 * unit)
        eq(n.db.lifetime.zones["inst:349"].measuredCopper, 2 * unit + 95000)
    end)

    test("Only the new stack counts when HIVE sells old and new copies together", function()
        local e, n = setup({ initial = { [2] = stack("old", 3) } })
        e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver, 3 Copper.")
        loot(e, 1, 2)
        check(n, 10203, 0, 2 * unit)
        e.FireEvent("MERCHANT_SHOW")
        e.HIVEFarmMerchantSellBtn:Click()
        eq(#e.state.soldItems, 2)
        check(n, 10203, 2 * unit, 0)
        eq(#e.state.buyback, 2)
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_UPDATE")
        e.FireEvent("PLAYER_MONEY")
        check(n, 10203, 2 * unit, 0)
        n.db.prices.deductRepairs, n.db.session.repairCopper = true, 5000
        eq(n.Tracker.GetStats().net, 10203 + 2 * unit - 5000)
        n.Tracker.RemoveItem(n.Tracker.LootKey(link))
        check(n, 10203, 2 * unit, 0, 2 * unit)
        e.FireEvent("PLAYER_LOGOUT")
        local _, alt = boot({ savedDB = n.db, charName = "Alt" })
        check(alt, 10203, 2 * unit, 0, 2 * unit)
        alt.Tracker.ResetSession(false)
        check(alt, 0, 0, 0)
    end)

    test("Without buyback APIs a paid HIVE click still counts but wallet increases alone never do", function()
        local e, n = setup({ history = false })
        loot(e, 1, 2)
        e.FireEvent("MERCHANT_SHOW")
        e.state.money = e.state.money + 12345
        e.FireEvent("PLAYER_MONEY")
        check(n, 0, 0, 2 * unit)
        e.HIVEFarmMerchantSellBtn:Click()
        check(n, 0, 2 * unit, 0)
    end)

    test("Only proven consolidation before opening the merchant carries the original receipts", function()
        for _, when in ipairs({ "before", "atVendor" }) do
            local e, n, bags = setup()
            loot(e, 1, 2)
            loot(e, 2, 3)
            if when == "atVendor" then e.FireEvent("MERCHANT_SHOW") end
            bags[1].stackCount, bags[2] = 5, nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            check(n, 0, 0, 5 * unit)
            if when == "before" then e.FireEvent("MERCHANT_SHOW") end
            manual(e, 1, "bpm")
            if when == "before" then check(n, 0, 5 * unit, 0)
            else check(n, 0, 0, 5 * unit) end
        end
    end)

    test("Manual sale and HIVE click in one bag update each pay exactly once", function()
        for _, clicked in ipairs({ 1, 2 }) do
            local e, n, bags = setup()
            local manualSlot = 3 - clicked
            loot(e, 1, 3)
            loot(e, 2, 2)
            bags[manualSlot].isLocked = true
            e.FireEvent("MERCHANT_SHOW")
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, 1)
            eq(e.state.soldItems[1].slot, clicked)
            bags[manualSlot].isLocked = false
            manual(e, manualSlot, "mpb")
            check(n, 0, 5 * unit, 0)
            e.FireEvent("MERCHANT_UPDATE")
            e.FireEvent("BAG_UPDATE_DELAYED")
            check(n, 0, 5 * unit, 0)
        end
    end)

    test("The same proof can be used after a rejected click but cannot be spent twice", function()
        for _, when in ipairs({ "rejected", "timeout", "paid" }) do
            local e, n, bags = setup()
            loot(e, 1)
            loot(e, 2)
            bags[2].isLocked = true
            e.FireEvent("MERCHANT_SHOW")
            if when ~= "paid" then
                e.C_Container.UseContainerItem = function()
                    if when == "rejected" then error("rejected") end
                end
            end
            e.HIVEFarmMerchantSellBtn:Click()
            if when == "paid" then
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.FireEvent("MERCHANT_UPDATE")
                e.FireEvent("PLAYER_MONEY")
            else
                for _, t in ipairs(e.state.timers) do if t.delay == 1.5 then t.cb() end end
                manual(e, 1)
            end
            eq(n.Tracker.GetStats().salesCopper, unit, when)
            eq(n.Tracker.GetStats().unsoldCopper, unit, when)
        end
    end)

    local eventOrders = { "bmp", "bpm", "mbp", "mpb", "pmb", "pbm" }
    test("Manual sales need matching bag, vendor and money changes in any order", function()
        for _, order in ipairs(eventOrders) do
            local e, n = setup()
            loot(e, 1, 3)
            loot(e, 2)
            e.FireEvent("MERCHANT_SHOW")
            manual(e, 1, order)
            check(n, 0, 3 * unit, unit)
            manual(e, 2, order)
            e.FireEvent("MERCHANT_UPDATE")
            e.FireEvent("PLAYER_MONEY")
            e.FireEvent("BAG_UPDATE_DELAYED")
            check(n, 0, 4 * unit, 0)
            eq(#e.state.soldItems, 0, "observer never sells anything")
        end
    end)

    test("A vendor sale and a personal repair can share the same wallet update", function()
        -- Insert a single-item durability update at every point among the
        -- bag, merchant and payment updates. Also cover the Repair All hook.
        local orders = { "bmp", "pmb" }
        for _, seq in ipairs(eventOrders) do
            for i = 0, #seq do
                orders[#orders + 1] = seq:sub(1, i) .. "d" .. seq:sub(i + 1)
            end
        end
        for _, via in ipairs({ "manual", "button" }) do
            for _, cost in ipairs({ 300, unit, 2000 }) do
                for _, order in ipairs(orders) do
                    local e, n, bags = setup()
                    loot(e, 1)
                    loot(e, 2, 2)
                    bags[2].isLocked = true
                    e.state.repairCost = cost
                    e.FireEvent("MERCHANT_SHOW")
                    if via == "button" then
                        e.C_Container.UseContainerItem = function() end
                        e.HIVEFarmMerchantSellBtn:Click()
                    end
                    for step in order:gmatch(".") do
                        if step == "p" then
                            if order:find("d") then e.state.money = e.state.money - cost else e.RepairAllItems(false) end
                            e.state.money = e.state.money + unit
                            e.FireEvent("PLAYER_MONEY")
                        elseif step == "m" then
                            buyback(e, 1)
                            e.FireEvent("MERCHANT_UPDATE")
                        elseif step == "d" then
                            e.state.repairCost = 0
                            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                        else
                            bags[1] = nil
                            e.FireEvent("BAG_UPDATE_DELAYED")
                        end
                    end
                    local desc = via .. " " .. order .. " " .. cost
                    eq(n.Tracker.GetStats().salesCopper, unit, desc)
                    eq(n.Tracker.GetStats().repairCopper, cost, desc)
                    eq(n.BagActions.GetPendingSales(), nil, desc)
                    e.FireEvent("MERCHANT_UPDATE")
                    e.FireEvent("PLAYER_MONEY")
                    e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                    check(n, 0, unit, 2 * unit)
                    eq(n.Tracker.GetStats().net, 3 * unit - cost, desc)
                    bags[2].isLocked = false
                    manual(e, 2)
                    check(n, 0, 3 * unit, 0)
                    eq(n.Tracker.GetStats().repairCopper, cost, desc)
                end
            end
        end
    end)

    test("Only a matching personal repair can explain a short vendor payment", function()
        for _, mode in ipairs({ "guild", "guildShort", "noSignal", "expired", "unreadable", "wrong", "noHistory" }) do
            local e, n, bags = setup({ history = false })
            loot(e, 1)
            e.state.repairCost = mode == "noSignal" and unit or 300
            e.FireEvent("MERCHANT_SHOW")
            e.C_Container.UseContainerItem = function() end
            e.HIVEFarmMerchantSellBtn:Click()
            if mode == "guild" or mode == "guildShort" then
                e.RepairAllItems(true)
                e.state.repairCost = 0
                e.state.money = e.state.money + unit - (mode == "guildShort" and 300 or 0)
            elseif mode == "noSignal" then
                -- A quote alone may fall when damaged gear leaves a bag.
                e.state.repairCost = 0
            else
                e.RepairAllItems(false)
                if mode == "expired" then e.state.now = e.state.now + 4 end
                if mode == "unreadable" then e.GetRepairAllCost = function() error("unavailable") end end
                e.state.money = e.state.money + unit + (mode == "wrong" and 1 or 0)
            end
            bags[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("PLAYER_MONEY")
            local paid = mode == "guild" or mode == "noHistory"
            eq(n.Tracker.GetStats().salesCopper, paid and unit or 0, mode)
            eq(n.Tracker.GetStats().repairCopper, mode == "noHistory" and 300 or 0, mode)
        end
    end)

    test("Closing the merchant can precede payment or buyback for an observed departure", function()
        for _, order in ipairs({ "cmp", "cpm", "mcp", "pcm", "lostHistory", "expired", "reopen",
            "world", "reset", "returned", "combat", "wrong", "noHistory" }) do
            local e, n, bags = setup()
            local item = loot(e, 1)
            e.FireEvent("MERCHANT_SHOW")
            bags[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            local steps = #order == 3 and order or order == "lostHistory" and "mcp" or "cmp"
            for step in steps:gmatch(".") do
                if step == "c" then
                    e.FireEvent("MERCHANT_CLOSED")
                    if order == "expired" then e.state.now = e.state.now + 2 end
                    if order == "reopen" then e.FireEvent("MERCHANT_SHOW") end
                    if order == "world" then e.FireEvent("PLAYER_LEAVING_WORLD") end
                    if order == "reset" then n.Tracker.ResetSession(true) end
                    if order == "returned" then bags[1] = item end
                    if order == "combat" then e.state.combat = true end
                    if order == "lostHistory" then e.GetNumBuybackItems = function() return 0 end end
                elseif step == "m" and order ~= "noHistory" then
                    buyback(e, 1)
                    e.FireEvent("MERCHANT_UPDATE")
                elseif step == "p" then
                    e.state.money = e.state.money + (order == "wrong" and unit - 1 or unit)
                    e.FireEvent("PLAYER_MONEY")
                end
            end
            local paid = #order == 3 or order == "lostHistory"
            eq(n.Tracker.GetStats().salesCopper, paid and unit or 0, order)
            eq(#e.state.soldItems, 0)
        end
    end)

    test("A delayed Repair All quote does not count the same repair twice", function()
        for _, via in ipairs({ "manual", "button" }) do
            for _, order in ipairs({ "pdbm", "pbmd", "bpdm", "pudbm", "bumpd", "bpucm", "bmp", "pbm", "bmpud" }) do
                local e, n, bags = setup()
                loot(e, 1)
                e.state.repairCost = 2000
                e.FireEvent("MERCHANT_SHOW")
                if via == "button" then
                    e.C_Container.UseContainerItem = function() end
                    e.HIVEFarmMerchantSellBtn:Click()
                end
                -- The click is observed before the server replaces the quote.
                e.state.hooks.RepairAllItems(false)
                for step in order:gmatch(".") do
                    if step == "p" then
                        e.state.money = e.state.money + unit - 2000
                        e.FireEvent("PLAYER_MONEY")
                    elseif step == "m" then
                        buyback(e, 1)
                        e.FireEvent("MERCHANT_UPDATE")
                    elseif step == "b" then
                        bags[1] = nil
                        e.FireEvent("BAG_UPDATE_DELAYED")
                    elseif step == "c" then
                        e.FireEvent("MERCHANT_CLOSED")
                    else
                        if step == "d" then e.state.repairCost = 0 end
                        e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                    end
                end
                local desc = via .. " " .. order
                eq(n.Tracker.GetStats().salesCopper, unit, desc)
                eq(n.Tracker.GetStats().repairCopper, 2000, desc)
                eq(n.Tracker.GetStats().net, unit - 2000, desc)
            end
        end
    end)

    test("A late durability event restores the baseline before subsequent manual sales", function()
        for _, repair in ipairs({ 300, unit }) do
            for _, wait in ipairs({ 0, 2, 15, "during" }) do
                local e, n, bags = setup()
                loot(e, 1)
                loot(e, 2, 2)
                e.state.repairCost = repair
                e.FireEvent("MERCHANT_SHOW")
                e.state.money = e.state.money - repair
                e.FireEvent("PLAYER_MONEY")
                e.state.repairCost = 0
                if wait ~= "during" then
                    e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                    e.state.now = e.state.now + wait
                end
                bags[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                buyback(e, 1)
                e.FireEvent("MERCHANT_UPDATE")
                if wait == "during" then e.FireEvent("UPDATE_INVENTORY_DURABILITY") end
                check(n, 0, 0, 3 * unit)
                e.state.money = e.state.money + unit
                e.FireEvent("PLAYER_MONEY")
                check(n, 0, unit, 2 * unit)
                manual(e, 2)
                check(n, 0, 3 * unit, 0)
                eq(n.Tracker.GetStats().repairCopper, repair)
            end
        end
    end)

    test("A repair billed before a bag refresh or a HIVE click never pays for a later sale", function()
        for _, via in ipairs({ "manual", "button" }) do
            for _, repair in ipairs({ 300, unit, 2000 }) do
                for _, order in ipairs({ "dbmp", "bmdp", "dbpm", "pdbm", "bmpd" }) do
                    local e, n, bags = setup({ history = via == "manual" and {} or false })
                    loot(e, 1)
                    e.state.repairCost = repair
                    e.FireEvent("MERCHANT_SHOW")
                    e.state.money = e.state.money - repair
                    e.FireEvent("PLAYER_MONEY")
                    if via == "manual" then
                        e.FireEvent("BAG_UPDATE_DELAYED")
                    else
                        e.C_Container.UseContainerItem = function() end
                        e.HIVEFarmMerchantSellBtn:Click()
                    end
                    local credited = false
                    local desc = via .. " " .. order .. " " .. repair
                    for step in order:gmatch(".") do
                        if step == "d" then
                            e.state.repairCost = 0
                            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                        elseif step == "b" then
                            bags[1] = nil
                            e.FireEvent("BAG_UPDATE_DELAYED")
                        elseif step == "m" then
                            if via == "manual" then buyback(e, 1) end
                            e.FireEvent("MERCHANT_UPDATE")
                        else
                            credited = true
                            e.state.money = e.state.money + unit
                            e.FireEvent("PLAYER_MONEY")
                        end
                        if not credited then eq(n.Tracker.GetStats().salesCopper, 0, desc) end
                    end
                    eq(n.Tracker.GetStats().repairCopper, repair, desc)
                    eq(n.BagActions.GetPendingSales(), nil, desc)
                    check(n, 0, unit, 0)
                end
            end
        end
    end)

    test("A repair hook from the same merchant opening can precede HIVE's listener", function()
        for _, when in ipairs({ "personal", "guild", "guildStale", "stale", "expired", "closed", "away" }) do
            local e, n, bags = setup()
            loot(e, 1)
            e.CanMerchantRepair = function() return when ~= "away" end
            e.state.repairCost = 300
            local guild = when == "guild" or when == "guildStale"
            if guild then e.state.hooks.RepairAllItems(true)
            else e.state.hooks.RepairAllItems() end
            if when == "expired" then e.state.now = e.state.now + 1 end
            if when == "closed" then e.FireEvent("MERCHANT_CLOSED") end
            e.FireEvent("MERCHANT_SHOW")
            if guild then
                if when == "guildStale" then e.FireEvent("UPDATE_INVENTORY_DURABILITY") end
                e.state.repairCost = 0
                e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                e.state.money = e.state.money - 300
                e.FireEvent("PLAYER_MONEY")
                eq(n.Tracker.GetStats().repairCopper, 0, when)
                manual(e, 1)
                check(n, 0, unit, 0)
            else
                bags[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                if when ~= "stale" then e.FireEvent("MERCHANT_CLOSED") end
                e.state.money = e.state.money + unit - 300
                e.FireEvent("PLAYER_MONEY")
                buyback(e, 1)
                e.FireEvent("MERCHANT_UPDATE")
                local paid = when == "personal" or when == "stale"
                eq(n.Tracker.GetStats().salesCopper, paid and unit or 0, when)
                eq(n.Tracker.GetStats().repairCopper, paid and 300 or 0, when)
            end
        end
    end)

    test("Pausing keeps vendor receipts but never charges paused repairs to the farm", function()
        for _, via in ipairs({ "manual", "button" }) do
            for _, mode in ipairs({ "all", "single", "closed", "first", "guild", "unproven" }) do
                local e, n, bags = setup({ history = via == "manual" and {} or false })
                loot(e, 1)
                loot(e, 2, 2)
                bags[2].isLocked = true
                n.Tracker.PauseSession()
                e.state.repairCost = 300
                e.FireEvent("MERCHANT_SHOW")
                if via == "button" then
                    e.C_Container.UseContainerItem = function() end
                    e.HIVEFarmMerchantSellBtn:Click()
                end
                if mode == "single" or mode == "first" then
                    e.state.repairCost = 0
                    e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                elseif mode ~= "unproven" then
                    e.state.hooks.RepairAllItems(mode == "guild")
                    e.state.repairCost = 0
                end
                if mode == "first" then
                    e.state.money = e.state.money - 300
                    e.FireEvent("PLAYER_MONEY")
                end
                bags[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                if via == "manual" then buyback(e, 1) end
                e.FireEvent("MERCHANT_UPDATE")
                if mode == "closed" then e.FireEvent("MERCHANT_CLOSED") end
                e.state.money = e.state.money + unit - ((mode == "first" or mode == "guild") and 0 or 300)
                e.FireEvent("PLAYER_MONEY")
                local desc = via .. " " .. mode
                eq(n.Tracker.GetStats().salesCopper, mode ~= "unproven" and unit or 0, desc)
                eq(n.Tracker.GetStats().repairCopper, 0, desc)
                eq(n.Tracker.GetStats().running, false, desc)
                if via == "manual" and mode ~= "closed" and mode ~= "unproven" then
                    bags[2].isLocked = false
                    manual(e, 2, "pmb")
                    check(n, 0, 3 * unit, 0)
                end
            end
        end
    end)

    test("The normal Repair All call may already have spent more than half the wallet", function()
        local e, n, bags = setup()
        loot(e, 1)
        e.state.money, e.state.repairCost = 4000, 3000
        e.FireEvent("PLAYER_MONEY")
        e.FireEvent("MERCHANT_SHOW")
        e.RepairAllItems()
        bags[1] = nil
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_CLOSED")
        buyback(e, 1)
        e.state.money = e.state.money + unit
        e.FireEvent("PLAYER_MONEY")
        eq(n.Tracker.GetStats().repairCopper, 3000)
        check(n, 0, unit, 0)
    end)

    test("A recent purchase cannot hide a sale whose value exactly covers the repair", function()
        for _, when in ipairs({ "purchase", "purchaseThenClose", "purchaseOnly" }) do
            local e, n, bags = setup()
            loot(e, 1)
            e.state.repairCost = unit
            e.FireEvent("MERCHANT_SHOW")
            e.state.money = e.state.money - 200
            e.FireEvent("PLAYER_MONEY")
            if when ~= "purchaseOnly" then e.RepairAllItems(false) end
            bags[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            if when == "purchaseThenClose" then e.FireEvent("MERCHANT_CLOSED") end
            buyback(e, 1)
            e.FireEvent("MERCHANT_UPDATE")
            if when ~= "purchaseOnly" then e.state.money = e.state.money + unit end
            e.FireEvent("PLAYER_MONEY")
            local paid = when ~= "purchaseOnly"
            check(n, 0, paid and unit or 0, paid and 0 or unit)
            eq(n.Tracker.GetStats().repairCopper, paid and unit or 0, when)
        end
    end)

    test("Only witnessed repairs can finish with the sale after the merchant closes", function()
        for _, via in ipairs({ "manual", "button" }) do
            for _, mode in ipairs({ "all", "single", "wrong", "guild", "quote", "reopen", "expired", "reset", "world" }) do
                local e, n, bags = setup()
                loot(e, 1)
                e.state.repairCost = 300
                e.FireEvent("MERCHANT_SHOW")
                if via == "button" then
                    e.C_Container.UseContainerItem = function() end
                    e.HIVEFarmMerchantSellBtn:Click()
                end
                bags[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                if mode == "single" then
                    e.state.repairCost = 0
                    e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                elseif mode ~= "quote" then
                    e.state.hooks.RepairAllItems(mode == "guild")
                end
                e.FireEvent("MERCHANT_CLOSED")
                if mode == "reopen" then e.FireEvent("MERCHANT_SHOW") end
                if mode == "expired" then e.state.now = e.state.now + 2 end
                if mode == "reset" then n.Tracker.ResetSession(true) end
                if mode == "world" then e.FireEvent("PLAYER_LEAVING_WORLD") end
                e.state.repairCost = 0
                e.state.money = e.state.money + unit - (mode == "wrong" and 299 or 300)
                buyback(e, 1)
                e.FireEvent("MERCHANT_UPDATE")
                e.FireEvent("PLAYER_MONEY")
                e.FireEvent("UPDATE_INVENTORY_DURABILITY")
                e.FireEvent("PLAYER_MONEY")
                local paid = mode == "all" or mode == "single"
                eq(n.Tracker.GetStats().salesCopper, paid and unit or 0, via .. " " .. mode)
                eq(n.Tracker.GetStats().repairCopper, paid and 300 or 0, via .. " " .. mode)
            end
        end
    end)

    test("Filtered loot pays out without silently changing the value or rate", function()
        for _, mode in ipairs({ "manual", "button" }) do
            local e, n = setup()
            n.db.prices.minQuality = 1
            loot(e, 1, 2)
            check(n, 0, 0, 0)
            n.Tracker.PauseSession()
            e.FireEvent("MERCHANT_SHOW")
            if mode == "manual" then manual(e, 1) else e.HIVEFarmMerchantSellBtn:Click() end
            check(n, 0, 2 * unit, 0, 2 * unit)
            eq(n.Tracker.GetStats().running, false)
            eq(n.Tracker.GetStats().hasData, true)
            eq(n.Tracker.GetStats().gph, 0)
            eq(n.Tracker.GetSessionDotState(), "paused")
            n.HandleSlash("gold")
            assert(e.state.chat[#e.state.chat - 1]:find(n.L.GOLD_EXCLUDED:format(n.FormatCoins(2 * unit)), 1, true))
        end
    end)

    test("A previous sale of old junk doesn't swallow the next manual receipt", function()
        for _, order in ipairs(eventOrders) do
            local e, n = setup({ initial = { [2] = stack("old", 3) } })
            loot(e, 1)
            e.FireEvent("MERCHANT_SHOW")
            manual(e, 2, order)
            check(n, 0, 0, unit)
            manual(e, 1, "mpb")
            check(n, 0, unit, 0)
        end
    end)

    test("A missing stack after a HIVE click needs the actual payment, even on a later event", function()
        for _, mode in ipairs({ "missing", "paidFirst", "paidLast", "rejected", "wrong", "merged", "unreadable", "timeout" }) do
            local e, n, bags = setup()
            loot(e, 1)
            e.FireEvent("MERCHANT_SHOW")
            e.C_Container.UseContainerItem = function() end
            e.HIVEFarmMerchantSellBtn:Click()
            if mode == "paidFirst" then
                e.state.money = e.state.money + unit
                e.FireEvent("PLAYER_MONEY")
                check(n, 0, 0, unit)
            end
            e.FireEvent("MERCHANT_CLOSED")
            if mode == "merged" then bags[2] = stack("merged", 2) end
            bags[1] = nil
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode ~= "paidFirst" then check(n, 0, 0, unit) end
            if mode == "timeout" then
                for _, t in ipairs(e.state.timers) do if t.delay == 1.5 then t.cb() end end
            end
            if mode == "paidLast" or mode == "timeout" then e.state.money = e.state.money + unit end
            if mode == "wrong" then e.state.money = e.state.money + unit + 1 end
            if mode == "unreadable" then e.GetMoney = function() error("unavailable") end end
            if mode == "rejected" then bags[1] = stack("looted-1") end
            e.FireEvent("PLAYER_MONEY")
            e.FireEvent("BAG_UPDATE_DELAYED")
            for _, t in ipairs(e.state.timers) do if t.delay == 1.5 then t.cb() end end
            local paid = mode == "paidFirst" or mode == "paidLast"
            eq(n.Tracker.GetStats().receivedCopper, paid and unit or 0, mode)
            eq(n.BagActions.GetPendingSales(), nil, mode)
        end
    end)

    test("A buyback with the original GUID cannot earn new session income", function()
        local e, n, bags = setup()
        local item = loot(e, 1, 2)
        loot(e, 3, 3)
        e.FireEvent("MERCHANT_SHOW")
        manual(e, 1)
        check(n, 0, 2 * unit, 3 * unit)
        e.state.money = e.state.money - 2 * unit
        e.state.buyback = {}
        bags[2] = item
        e.FireEvent("PLAYER_MONEY")
        e.FireEvent("MERCHANT_UPDATE")
        e.FireEvent("BAG_UPDATE_DELAYED")
        check(n, 0, 2 * unit, 3 * unit)
        manual(e, 2, "pmb")
        check(n, 0, 2 * unit, 3 * unit)
        manual(e, 3)
        check(n, 0, 5 * unit, 0)
    end)

    test("A buyback cannot swallow the next manual sale in any event order", function()
        for _, order in ipairs({ "bmp", "bpm", "mbp", "mpb", "pmb", "pbm" }) do
            local e, n, bags = setup({ history = { { link = other, price = unit, qty = 1 } } })
            local item = loot(e, 1, 2)
            loot(e, 3, 3)
            e.FireEvent("MERCHANT_SHOW")
            manual(e, 1)
            check(n, 0, 2 * unit, 3 * unit)
            for step in order:gmatch(".") do
                if step == "b" then
                    bags[2] = item
                    e.FireEvent("BAG_UPDATE_DELAYED")
                elseif step == "m" then
                    table.remove(e.state.buyback)
                    e.FireEvent("MERCHANT_UPDATE")
                else
                    e.state.money = e.state.money - 2 * unit
                    e.FireEvent("PLAYER_MONEY")
                end
            end
            check(n, 0, 2 * unit, 3 * unit)
            manual(e, 3)
            check(n, 0, 5 * unit, 0)
            eq(next(n.Diagnostics), nil, order)
        end
    end)

    test("A full buyback list needs a visible change, and can roll over several entries", function()
        for _, change in ipairs({ true, false }) do
            local history = {}
            for i = 1, 12 do
                history[i] = { link = change and other or link, price = unit, qty = 1 }
            end
            local e, n, bags = setup({ history = history })
            loot(e, 1)
            loot(e, 2)
            e.FireEvent("MERCHANT_SHOW")
            bags[1], bags[2] = nil, nil
            if change then buyback(e, 1); buyback(e, 1) end
            e.state.money = e.state.money + 2 * unit
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("PLAYER_MONEY")
            eq(n.Tracker.GetStats().receivedCopper, change and 2 * unit or 0)
        end
    end)

    test("Combined receipts are matched by price, variant and stack size, independent of bag order", function()
        local e, n, bags = setup()
        loot(e, 5, 2)
        loot(e, 1, 5)
        e.FireEvent("MERCHANT_SHOW")
        bags[1], bags[5] = nil, nil
        buyback(e, 2)
        buyback(e, 5)
        e.state.money = e.state.money + 7 * unit
        e.FireEvent("BAG_UPDATE_DELAYED")
        check(n, 0, 7 * unit, 0)
    end)

    test("A repair or an expired departure cannot swallow the next independent sale", function()
        for _, mode in ipairs({ "repaired", "expired", "expiredThenUpdate" }) do
            local e, n, bags = setup()
            loot(e, 1)
            loot(e, 2, 3)
            e.FireEvent("MERCHANT_SHOW")
            if mode == "repaired" then
                e.state.money = e.state.money - 4500
                e.FireEvent("PLAYER_MONEY")
            else
                bags[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.state.now = e.state.now + 3
                if mode == "expiredThenUpdate" then e.FireEvent("MERCHANT_UPDATE") end
            end
            manual(e, 2, "pmb")
            eq(n.Tracker.GetStats().salesCopper, 3 * unit, mode)
        end
    end)

    test("Old or mixed stacks and sales from the previous session never count", function()
        for _, mode in ipairs({ "mixed", "split", "old", "new", "late" }) do
            local e, n, bags = setup({ initial = { [1] = stack("old", 2) } })
            if mode == "mixed" then
                bags[1].stackCount = 3
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
                e.FireEvent("BAG_UPDATE_DELAYED")
            else
                loot(e, 2, 2)
            end
            if mode == "new" then n.Tracker.ResetSession(true) end
            e.FireEvent("MERCHANT_SHOW")
            if mode == "split" then
                bags[2].stackCount, bags[3] = 1, stack("split")
                e.FireEvent("BAG_UPDATE_DELAYED")
                manual(e, 3)
            elseif mode == "old" then
                manual(e, 1)
            elseif mode == "late" then
                e.C_Container.UseContainerItem = function(_, slot) bags[slot].isLocked = true end
                e.HIVEFarmMerchantSellBtn:Click()
                n.Tracker.ResetSession(true)
                bags[1], bags[2] = nil, nil
                e.FireEvent("BAG_UPDATE_DELAYED")
            else
                e.HIVEFarmMerchantSellBtn:Click()
            end
            eq(n.Tracker.GetStats().receivedCopper, 0, mode)
        end
    end)

    test("Pre-existing vendor receipts migrate once, without guessing from a price", function()
        local e, n = setup()
        loot(e, 1)
        loot(e, 2)
        e.FireEvent("MERCHANT_SHOW")
        manual(e, 1)
        e.FireEvent("MERCHANT_CLOSED")
        e.FireEvent("PLAYER_LOGOUT")
        n.db.session.salesCopper, n.db.session.valuedSalesCopper = nil, nil
        local _, nn = boot({ savedDB = n.db })
        check(nn, 0, unit, unit)
        nn.Tracker.RemoveItem(nn.Tracker.LootKey(link))
        local _, third = boot({ savedDB = nn.db })
        check(third, 0, unit, 0, unit)
    end)

    test("Moves, gaps, resets and unrelated wallet changes do not prove a sale", function()
        for _, mode in ipairs({ "money", "noMoney", "noHistory", "wrongLink", "wrongQty", "wrongPrice", "extraMoney",
            "secretLink", "secretMoney", "secretPrice", "unreadable", "moved", "new", "combat", "close", "expired" }) do
            local e, n, bags = setup()
            loot(e, 1)
            e.FireEvent("MERCHANT_SHOW")
            if mode == "moved" then bags[2] = bags[1] end
            if mode == "combat" then e.state.combat = true end
            if mode == "close" then e.FireEvent("MERCHANT_CLOSED") end
            if mode ~= "money" then bags[1] = nil end
            e.FireEvent("BAG_UPDATE_DELAYED")
            if mode == "new" then n.Tracker.ResetSession(true) end
            if mode == "expired" then e.state.now = e.state.now + 3 end
            if mode ~= "noHistory" then
                buyback(e, mode == "wrongQty" and 2 or 1, mode == "wrongLink" and other or link,
                    mode == "wrongPrice" and 42 or unit)
            end
            if mode == "secretLink" then e.state.secretValues[link] = true end
            if mode == "secretPrice" then e.state.secretValues[unit] = true end
            if mode == "unreadable" then e.GetBuybackItemInfo = function() error("unavailable") end end
            if mode ~= "noMoney" then e.state.money = e.state.money + (mode == "extraMoney" and unit + 1 or unit) end
            if mode == "secretMoney" then e.state.secretValues[e.state.money] = true end
            e.FireEvent("MERCHANT_UPDATE")
            e.FireEvent("PLAYER_MONEY")
            eq(n.Tracker.GetStats().receivedCopper, 0, mode)
        end
    end)

    test("Damaged gear sells for tooltip price, refreshes on repair and keeps full vendor value for hold checks", function()
        local armorLink = "|cff1eff00|Hitem:14551::::::::60:::::::|h[Damaged Plate]|h|r"
        local function setupArmor(ahPrice)
            local e, n, bags = setup()
            e.state.items[14551] = {
                id = 14551, name = "Damaged Plate", link = armorLink,
                quality = 2, icon = 132629, sellPrice = 8000, bindType = 2, classID = 4,
            }
            if ahPrice then
                e.Auctionator = { API = { v1 = {
                    GetAuctionPriceByItemLink = function() return ahPrice end,
                    IsAuctionDataExactByItemLink = function() return true end,
                } } }
            end
            return e, n, bags
        end

        -- 1. HIVE button sale with 75/100 durability (6000c) while AH net (7125c) stays below full 8000c vendor price
        do
            local e, n, bags = setupArmor(7500)
            bags[1] = {
                guid = "damaged-1", itemID = 14551, stackCount = 1, hyperlink = armorLink,
                quality = 2, isBound = false, durability = 75, maxDurability = 100,
            }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(armorLink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.MerchantFrame:Show()
            e.FireEvent("MERCHANT_SHOW")
            local q = n.BagActions.GetMerchantQueue()
            eq(#q, 1, "holdForValue still compares against full meta.sellPrice")
            eq(q[1].unitPrice, 6000, "preview reflects damaged tooltip price")
            eq(q[1].totalValue, 6000, "total reflects damaged tooltip price")
            e.HIVEFarmMerchantSellBtn:Click()
            eq(#e.state.soldItems, 1)
            eq(n.Tracker.GetStats().salesCopper, 6000, "button sale confirms exact damaged payout")
            eq(n.Tracker.GetStats().unsoldCopper, 0)
        end

        -- 2. Repairing at the merchant refreshes preview via UPDATE_INVENTORY_DURABILITY before click
        do
            local e, n, bags = setupArmor(3000)
            bags[1] = {
                guid = "damaged-2", itemID = 14551, stackCount = 1, hyperlink = armorLink,
                quality = 2, isBound = false, durability = 75, maxDurability = 100,
            }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(armorLink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.MerchantFrame:Show()
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.GetMerchantQueue()[1].totalValue, 6000)
            bags[1].durability = 100
            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
            eq(n.BagActions.GetMerchantQueue()[1].totalValue, 8000, "repair refreshes merchant offer to full price")
            e.HIVEFarmMerchantSellBtn:Click()
            eq(n.Tracker.GetStats().salesCopper, 8000, "repaired sale confirms full payout")
        end

        -- 3. Manual sales via VendorReceipts match damaged tooltip price and update after repair
        for _, order in ipairs({ "bmp", "pmb", "mpb" }) do
            local e, n, bags = setupArmor(3000)
            bags[1] = {
                guid = "damaged-m1", itemID = 14551, stackCount = 1, hyperlink = armorLink,
                quality = 2, isBound = false, durability = 75, maxDurability = 100, tooltipSellPrice = 5432,
            }
            bags[2] = {
                guid = "damaged-m2", itemID = 14551, stackCount = 1, hyperlink = armorLink,
                quality = 2, isBound = false, durability = 50, maxDurability = 100,
            }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(armorLink))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(armorLink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            for step in order:gmatch(".") do
                if step == "b" then
                    bags[1] = nil
                    e.FireEvent("BAG_UPDATE_DELAYED")
                elseif step == "m" then
                    buyback(e, 1, armorLink, 5432)
                    e.FireEvent("MERCHANT_UPDATE")
                else
                    e.state.money = e.state.money + 5432
                    e.FireEvent("PLAYER_MONEY")
                end
            end
            eq(n.Tracker.GetStats().salesCopper, 5432, "manual damaged sale matches tooltipSellPrice: " .. order)

            -- Repair second piece at vendor before selling manually for full 8000c
            bags[2].durability = 100
            e.FireEvent("UPDATE_INVENTORY_DURABILITY")
            bags[2] = nil
            buyback(e, 1, armorLink, 8000)
            e.state.money = e.state.money + 8000
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_UPDATE")
            e.FireEvent("PLAYER_MONEY")
            eq(n.Tracker.GetStats().salesCopper, 5432 + 8000, "repaired manual sale matches full price: " .. order)
        end

        -- 4. Missing SellPrice tooltip line falls back cleanly to meta.sellPrice
        do
            local e, n, bags = setupArmor(3000)
            e.C_TooltipInfo.GetBagItem = function() return { lines = {} } end
            bags[1] = {
                guid = "damaged-fb", itemID = 14551, stackCount = 1, hyperlink = armorLink,
                quality = 2, isBound = false, durability = 75, maxDurability = 100,
            }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(armorLink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.GetMerchantQueue()[1].unitPrice, 8000, "fallback to meta.sellPrice when tooltip has no price line")
        end

        -- 5. Zero-copper damaged SellPrice is not offered so awaitingSale never stalls on due == 0
        do
            local e, n, bags = setupArmor(3000)
            bags[1] = {
                guid = "damaged-zero", itemID = 14551, stackCount = 1, hyperlink = armorLink,
                quality = 2, isBound = false, durability = 0, maxDurability = 100, tooltipSellPrice = 0,
            }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(armorLink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            eq(#n.BagActions.GetMerchantQueue(), 0, "0-copper damaged gear is withheld instead of offering a 0c batch")
        end
    end)

    test("13th identical manual stack matches full buyback list only with a fresh MERCHANT_UPDATE", function()
        for _, order in ipairs(eventOrders) do
            local history = {}
            for i = 1, 12 do history[i] = { link = link, price = unit, qty = 1 } end
            local e, n = setup({ history = history })
            loot(e, 1)
            loot(e, 2)
            e.FireEvent("MERCHANT_SHOW")
            manual(e, 1, order)
            eq(n.Tracker.GetStats().salesCopper, unit, "13th stack matched in order " .. order)
            manual(e, 2, order)
            eq(n.Tracker.GetStats().salesCopper, 2 * unit, "14th stack matched in order " .. order)
        end

        -- Negative guards: stale MERCHANT_UPDATE or buyback shrink must not authorize deletion + unrelated money
        for _, guard in ipairs({ "staleUpdate", "shrinkBefore", "shrinkPending" }) do
            local history = {}
            for i = 1, 12 do history[i] = { link = link, price = unit, qty = 1 } end
            local e, n, bags = setup({ history = history })
            loot(e, 1)
            e.FireEvent("MERCHANT_SHOW")
            if guard == "staleUpdate" then
                e.FireEvent("MERCHANT_UPDATE")
                e.state.now = e.state.now + 2
                bags[1] = nil
                e.state.money = e.state.money + unit
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.FireEvent("PLAYER_MONEY")
            elseif guard == "shrinkBefore" then
                e.FireEvent("MERCHANT_UPDATE")
                table.remove(e.state.buyback)
                e.FireEvent("MERCHANT_UPDATE")
                bags[1] = nil
                e.state.money = e.state.money + unit
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.FireEvent("PLAYER_MONEY")
            else
                bags[1] = nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                e.FireEvent("MERCHANT_UPDATE")
                table.remove(e.state.buyback)
                e.FireEvent("MERCHANT_UPDATE")
                buyback(e, 1)
                e.state.money = e.state.money + unit
                e.FireEvent("PLAYER_MONEY")
            end
            eq(n.Tracker.GetStats().receivedCopper, 0, guard)
        end
    end)
end
