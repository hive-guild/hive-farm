return function(test, eq, boot, stub, addonDir)
    local function link(id, suffix)
        return ("|cnIQ2:|Hitem:%d::::::%s::60:::::::|h[Boots]|h|r"):format(id, suffix or "")
    end
    local function metadata(e, id, quality, class)
        e.state.items[id] = { id = id, name = "Boots", link = link(id), quality = quality or 1,
            sellPrice = 100, classID = class or 7, icon = 132535, bindType = 2 }
    end

    test("A broken HUD cannot stop the clock, zone reconciliation, databar or auto-pause", function()
        local e, n = stub.LoadAddon(addonDir)
        e.pcall = pcall
        local create = e.CreateFrame
        e.CreateFrame = function(kind, name, ...)
            if name == "HIVEFarmHUD" then error("private payload") end
            return create(kind, name, ...)
        end
        e.FireEvent("ADDON_LOADED", "HIVEFarm")
        e.FireEvent("PLAYER_LOGIN")
        e.FireEvent("PLAYER_ENTERING_WORLD")
        eq(e.HIVEFarmHUD, nil)
        eq(n.Diagnostics.LOGIN_UI, 1)
        eq(#e.state.tickers, 1)
        n.Tracker.StartSession()
        local broker, zone = 0, 0
        local reconcile = n.Lockouts.ReconcileZone
        n.Lockouts.ReconcileZone = function(...) zone = zone + 1; return reconcile(...) end
        n.MinimapButton.RefreshBroker = function() broker = broker + 1 end
        e.state.now = e.state.now + 1
        e.state.tickers[1].cb()
        eq(zone, 1)
        eq(broker, 1)
        e.state.resting = true
        e.state.tickers[1].cb()
        eq(n.db.session.autoPauseReason, "resting")
        for i = 1, 200 do n.Guard("test", error, "private payload " .. i) end
        eq(n.Diagnostics.test, 99)
        for label, count in pairs(n.Diagnostics) do
            assert(label == "test" or label == "LOGIN_UI")
            eq(type(count), "number")
        end
    end)

    test("A failed HUD repaint cannot keep an expired lockout on the clock", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        e.pcall = pcall
        n.HUD.Refresh = function() error("private payload") end
        n.db.lockouts = { { time = e.state.now - 3599 } }
        n.db.entryDeniedUntil = e.state.now + 1
        for _ = 1, 5 do
            e.state.now = e.state.now + 1
            e.state.tickers[1].cb()
        end
        eq(#n.db.lockouts, 0)
        eq(n.db.entryDeniedUntil, nil)
        eq(n.Diagnostics.hud, 1, "the next tick is idle")
        eq(n.Diagnostics.clock, nil)
    end)

    test("The latest and value lists track ties, repeats, removals and new sessions independently", function()
        local e, n = boot()
        local t = n.Tracker
        n.db.hud.lootSort = "latest"
        t.StartSession()
        local sorted = t.GetSortedItems
        t.GetSortedItems = function() error("latest asked for value order") end
        for id = 10001, 10020 do metadata(e, id); t.AddLootedItem(link(id), id, id - 10000) end
        local latest = t.GetLatestItems()
        t.GetSortedItems = sorted
        local value = t.GetSortedItems()
        for i = 1, 10 do
            local id = 10000 + i
            t.AddLootedItem(link(id), id, 1)
            eq(t.GetLatestItems(), latest)
            eq(latest[1].id, id)
            eq(t.GetSortedItems(), value)
            eq(value[1].id, 10020)
        end
        t.RemoveItem(latest[1].key)
        eq(#t.GetSortedItems(), 19)
        eq(t.GetLatestItems()[1].id, 10009)
        n.HUD.SetShown(false)
        n.Window.Show("session")
        n.Window.Toggle()
        local weak = setmetatable({ n.db.session.items, n.db.session.recent, t.GetSortedItems(), t.GetLatestItems() }, { __mode = "v" })
        t.ResetSession(true)
        collectgarbage("collect")
        eq(next(weak), nil, "hidden views released the old lists")
        eq(#t.GetLatestItems(), 0)
        eq(#t.GetSortedItems(), 0)
    end)

    test("Item data resolves every character and suffix for one ID and leaves unrelated drops alone", function()
        local _, n = boot({ charName = "First" })
        n.Tracker.StartSession()
        n.Tracker.AddLootedItem(link(10002, -19), 10002, 1)
        local e, m = boot({ charName = "Second", savedDB = n.db })
        local t = m.Tracker
        t.AddLootedItem(link(10002, -19), 10002, 2)
        t.AddLootedItem(link(10002, -20), 10002, 3)
        t.AddLootedItem(link(10003), 10003, 1)
        eq(#t.GetLatestItems(), 4)
        local calls, count = 0, m.LootIdentity.LootedCount
        m.LootIdentity.LootedCount = function(entry)
            calls = calls + 1
            eq(entry.id, 10002)
            return count(entry)
        end
        metadata(e, 10002, 2, 4)
        t.OnItemDataLoaded(10002, true)
        t.OnItemDataLoaded(10002, true)
        eq(calls, 3)
        eq(m.db.session.pendingCount, 1)
        eq(m.db.session.itemCopper, 600)
        eq(t.GetLatestItems()[1].id, 10003)
        eq(t.GetSortedItems()[1].count, 3)
        m.LootIdentity.LootedCount = count
        m.db.prices.minQuality = 2
        metadata(e, 10003)
        t.OnItemDataLoaded(10003, true)
        eq(#t.GetLatestItems(), 3)
        eq(#t.GetSortedItems(), 3)
        eq(m.db.session.pendingCount, 0)
    end)

    test("A vendor click between cache fill and the item event keeps the quality check indexed", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        t.AddLootedItem(link(10002), 10002, 1)
        local entry = t.GetLatestItems()[1]
        metadata(e, 10002)
        t.ForceVendorItem(entry.key)
        e.FireEvent("GET_ITEM_INFO_RECEIVED", 10002, true)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
        eq(n.db.session.pendingCount, 0)
        eq(n.db.session.itemCopper, 100)
        eq(entry.pendingDropAlertQty, nil)
        eq(entry.pendingQualityCheck, nil)
    end)

    test("New releases interrupted loot clicks and menus without acting on the next session", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        local t = n.Tracker
        t.StartSession()
        metadata(e, 10002)
        t.AddLootedItem(link(10002), 10002, 1)
        n.Window.Show("session")
        local page
        for _, f in ipairs(e.state.frames) do
            if f.lootRows and f.RequestNew then page = f end
        end
        local tile, row = n.HUD.View.compact.lootRows[1], page.lootRows[1]
        page:RequestNew()
        tile._scripts.OnMouseDown(tile, "RightButton")
        row._scripts.OnClick(row, "RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), true)
        row._scripts.OnMouseDown(row, "LeftButton")
        local weak = setmetatable({ n.db.session, n.db.session.items, row._entry }, { __mode = "v" })
        t.ResetSession(true)
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false)
        collectgarbage("collect")
        eq(next(weak), nil)
        t.AddLootedItem(link(10002), 10002, 1)
        row._scripts.OnClick(row, "LeftButton")
        eq(t.GetLatestItems()[1].forcedVendor, nil)
        tile._mouseOver = true
        tile._scripts.OnMouseUp(tile, "RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false)
    end)

    test("Stats repaint once after a loot burst while the books change with each drop", function()
        local e, n = boot()
        n.Tracker.StartSession()
        metadata(e, 10002)
        n.Window.Show("stats")
        local calls, snapshot = 0, n.Tracker.GetLifetimeStats
        n.Tracker.GetLifetimeStats = function(...) calls = calls + 1; return snapshot(...) end
        local first = #e.state.timers + 1
        for i = 1, 10 do
            n.Tracker.AddLootedItem(link(10002), 10002, 1)
            eq(n.db.session.itemCopper, i * 100)
        end
        for i = first, #e.state.timers do
            local timer = e.state.timers[i]
            if timer.delay == 0 then timer.cb() end
        end
        eq(calls, 1)
        n.Emit("PRICES_UPDATED")
        eq(calls, 2)
    end)

    test("BootyBayBroker honours readiness, callbacks, source, age, exact links and vendor priority", function()
        local ready, notify, owner, asked, age, source, price = false, nil, nil, {}, 10, "scan", 20000
        local api = {
            VERSION = 1,
            RegisterForPriceUpdate = function(name, fn) owner, notify = name, fn; return true end,
            PricesReady = function() return ready end,
            GetItemPrice = function(item)
                asked[#asked + 1] = item
                if item == link(10002, -19) then return price, source, age end
                if item == 10002 then return 999999, "scan", 5 end
            end,
        }
        local e, n = boot({ globals = { BootyBayBrokerAPI = api } })
        metadata(e, 10002, 2, 4)
        local p, item = n.Prices, link(10002, -19)
        eq(owner, "HIVEFarm")
        eq(p.IsInstalled("bbb"), true)
        eq(p.IsAvailable("bbb"), false)
        n.Tracker.StartSession()
        n.Tracker.AddLootedItem(item, 10002, 1)
        eq(#asked, 0)
        ready = true
        notify()
        eq(n.db.session.itemCopper, 19000)
        eq(p.GetQuote(item, 10002).source, "BBB")
        source, age = "delivered", 2 * 86400
        notify()
        local q = p.GetQuote(item, 10002)
        eq(q.stale, true)
        eq(q.hasQuote, false)
        age = 1
        eq(p.GetQuote(item, 10002).source, "BBBData")
        eq(p.GetQuote(link(10002, -20), 10002).source, "VND")
        for _, v in ipairs(asked) do assert(v == item or v == link(10002, -20)) end
        ready = false
        eq(p.GetQuote(item, 10002).source, "VND")
        ready = true
        n.db.prices.priority = { "vendor", "bbb" }
        eq(p.GetQuote(item, 10002).source, "VND")
        local before, repaints = #asked, 0
        n.On("PRICES_UPDATED", function() repaints = repaints + 1 end)
        notify()
        n.db.prices.priority, n.db.prices.enabled.bbb = { "bbb", "vendor" }, false
        notify()
        eq(repaints, 0, "inactive broker prices cannot trigger a full session revaluation")
        for _ = 1, 10 do e.state.tickers[1].cb() end
        eq(#asked, before)
    end)

    test("Late broker locks refresh bag offers without replacing prices from another character", function()
        for _, mode in ipairs({ "disabled", "afterVendor", "loading" }) do
            local e, n = boot({ charName = "Farm" })
            metadata(e, 10002)
            e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10000 end } } }
            n.Tracker.StartSession()
            n.Tracker.AddLootedItem(link(10002), 10002, 1)
            eq(n.db.session.itemCopper, 9500)
            if mode == "disabled" then n.db.prices.enabled.bbb = false end
            if mode == "afterVendor" then n.db.prices.priority = { "vendor", "bbb" } end
            e.FireEvent("PLAYER_LOGOUT")
            local f, m = boot({ savedDB = n.db, charName = "Bank" })
            metadata(f, 10002)
            local de, bags, notify = 0, 0, nil
            m.Disenchant.Scan = function() de = de + 1 end
            m.BagActions.ScanHudActions = function() bags = bags + 1 end
            f.BootyBayBrokerAPI = {
                VERSION = 1, IsPlayerLocked = function() return true end,
                PricesReady = function() return mode ~= "loading" end,
                GetItemPrice = function() return 5000, "scan", 0 end,
                RegisterForPriceUpdate = function(_, cb) notify = cb; return true end,
            }
            f.FireEvent("ADDON_LOADED", "BootyBayBroker")
            eq(m.db.session.itemCopper, 9500, mode)
            eq(m.BootyBay.Allows(0, 1), false)
            eq(de, 1)
            eq(bags, 1)
            if mode ~= "loading" then
                notify()
                eq(m.db.session.itemCopper, 9500, mode)
            end
        end
    end)

    test("Price-only and unregistered brokers are read on demand and never grant unknown locks", function()
        local e, n = boot()
        metadata(e, 10003)
        local p, item, price = n.Prices, link(10003), 1000
        local api = { VERSION = 1, GetItemPrice = function() return price, "scan", 0 end }
        e.BootyBayBrokerAPI = api
        e.FireEvent("ADDON_LOADED", "BootyBayBroker")
        eq(p.GetQuote(item, 10003).value, 950)
        eq(n.BootyBay.Allows(0, 1), false)
        api.RegisterForPriceUpdate = function() return false end
        n.BootyBay.Connect()
        price = 2000
        eq(p.GetQuote(item, 10003).value, 1900)
        local hidden = {}
        e.state.secretValues[hidden] = true
        for _, bad in ipairs({ function() error("offline") end, function() return hidden end, function() return nil end,
            function() return 0 end, function() return true end }) do
            api.IsPlayerLocked = bad
            eq(n.BootyBay.Allows(0, 1), false)
        end
        api.IsPlayerLocked = function() return false end
        eq(n.BootyBay.Allows(0, 1), true)
        for _, bad in ipairs({ function() error("offline") end, function() return hidden, "scan", 0 end,
            function() return 5000, hidden, 0 end, function() return 5000, "scan", hidden end,
            function() return 5000, "invalid", 0 end, function() return 5000, "scan", -1 end }) do
            api.GetItemPrice = bad
            eq(p.GetQuote(item, 10003).source, "VND")
        end
        api.VERSION = 2
        eq(n.BootyBay.Allows(0, 1), false)
        eq(p.IsAvailable("bbb"), false)
        e.BootyBayBrokerAPI = setmetatable({}, { __index = function() error("not ready") end })
        eq(n.BootyBay.Allows(0, 1), false)
        eq(p.GetQuote(item, 10003).source, "VND")
    end)
end
