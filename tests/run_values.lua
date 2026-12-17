return function(test, eq, boot)
    local orb = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
    local gray = "|cff9d9d9d|Hitem:9001::::::::60:::::::|h[Broken Fang]|h|r"

    local function setPrices(env)
        env.state.items[12811] = { name = "Righteous Orb", link = orb, quality = 1, sellPrice = 10000 }
        env.state.items[9001] = { name = "Broken Fang", link = gray, quality = 0, sellPrice = 5000 }
        env.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100000 end } } }
    end

    local function zone(env, inside)
        env.state.inInstance = inside
        env.state.instanceType = inside and "party" or "none"
        env.state.instanceID = inside and 349 or 0
        env.state.instanceName = inside and "Maraudon" or ""
        env.FireEvent("ZONE_CHANGED_NEW_AREA")
    end

    local function loginInside(prev, name, realm)
        local stub = dofile("tests/wowstub.lua")
        local env, ns = stub.LoadAddon(arg[1] or "HIVEFarm", {
            savedDB = prev.HIVEFarmDB, now = prev.state.now + 60, charName = name, realm = realm,
        })
        zone(env, true)
        env.FireEvent("ADDON_LOADED", "HIVEFarm")
        env.FireEvent("PLAYER_LOGIN")
        env.FireEvent("PLAYER_ENTERING_WORLD")
        return env, ns
    end

    test("character and realm own separate runs with one shared session and lockout list", function()
        local a, na = boot({ charName = "Mage", realm = "East" })
        na.Tracker.StartSession()
        zone(a, true)
        a.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
        a.state.now = a.state.now + 300
        a.FireEvent("PLAYER_LOGOUT")
        local b, nb = loginInside(a, "Mage", "West")
        eq(nb.Tracker.GetRunState().elapsed, 0)
        b.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
        b.state.now = b.state.now + 180
        zone(b, false)
        local hb = nb.Tracker.GetRunHistory()[1]
        eq(hb.duration, 180)
        eq(hb.owner, "Mage-West")
        eq(hb.copper, 50000)
        eq(select(2, nb.Lockouts.GetSlots()), 2)
        b.FireEvent("PLAYER_LOGOUT")
        local bank, nk = boot({ charName = "Bank", savedDB = b.HIVEFarmDB, now = b.state.now + 10 })
        eq(nk.Tracker.GetRunState().active, false)
        bank.FireEvent("PLAYER_LOGOUT")
        local c, nc = loginInside(bank, "Mage", "East")
        eq(nc.Tracker.GetRunState().elapsed, 300)
        eq(nc.Tracker.GetRunState().copper, 100000)
        c.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 2 Gold.")
        eq(select(2, nc.Lockouts.GetSlots()), 2)
        zone(c, false)
        eq(nc.Tracker.GetRunHistory()[1].owner, "Mage-East")
        eq(nc.Tracker.GetRunHistory()[1].copper, 120000)
        eq(nc.Tracker.GetStats().gross, 170000)
    end)

    test("5/h uses complete measured runs including zero-gold combat but excludes Ready and partial runs", function()
        local e, n = boot()
        local t = n.Tracker
        local function enter()
            e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
            zone(e, true)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 300
        end
        enter()
        zone(e, false)
        eq(t.GetRunHistory()[1].measured, false)
        eq(#t.GetLifetimeStats().zones, 0)
        t.StartSession()
        enter()
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
        zone(e, false)
        enter()
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
        local z = t.GetLifetimeStats().zones[1]
        eq(z.total, 200000)
        eq(z.measuredRuns, 1)
        eq(z.avgPerRun, 100000)
        eq(z.capGph, 500000)
        zone(e, false)
        enter()
        zone(e, false)
        eq(t.GetRunHistory()[1].measured, true)
        eq(t.GetRunHistory()[1].copper, 0)
        eq(t.GetLifetimeStats().zones[1].capGph, 333333)
        t.ResetSession(false)
        enter()
        zone(e, false)
        z = t.GetLifetimeStats().zones[1]
        eq(z.runs, 3)
        eq(z.measuredRuns, 3)
        eq(z.avgPerRun, 66667)
        eq(#t.GetRunHistory(), 5)
        eq(t.GetBestRuns()[1].count, 5)
    end)

    test("confirmed plus estimate equals gross even with losses and price overrides", function()
        local e, n = boot()
        local t = n.Tracker
        setPrices(e)
        t.StartSession()
        zone(e, true)
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
        t.AddLootedItem(gray, 9001, 2)
        t.AddLootedItem(orb, 12811, 1)
        e.state.now = e.state.now + 600
        t.AddRepairCost(130000)
        local st = t.GetStats()
        eq(st.vendorCopper, 10000)
        eq(st.ahEstCopper, 95000)
        eq(st.confirmed, 20000)
        eq(st.net, -15000)
        eq(st.netGph, -90000)
        eq(t.GetLifetimeStats().gross, 115000)
        eq(t.GetLifetimeStats().confirmed, 20000)
        eq(t.GetLifetimeStats().total, -15000)
        eq(t.GetLifetimeStats().avgGph, -90000)
        assert(t.FormatShareText("session"):find("/h*", 1, true))
        local key = t.ItemKey(orb, 12811)
        t.ToggleForceVendorItem(key)
        eq(t.GetStats().confirmed, 30000)
        eq(t.GetRunState().confirmed, 30000)
        assert(not t.FormatShareText("session"):find("*", 1, true))
        t.ToggleForceVendorItem(key)
        t.ResetSession(true)
        zone(e, false)
        eq(t.GetRunHistory()[1].confirmed, 20000)
        eq(t.GetRunHistory()[1].copper, 115000)
        assert(t.FormatShareText("run"):find("*", 1, true))
        eq(t.GetLifetimeStats().total, -15000)
    end)

    test("late prices across exit, session commit and reload apply exactly once", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        zone(e, true)
        e.state.now = e.state.now + 300
        t.AddLootedItem(orb, 12811, 2)
        eq(t.GetStats().pendingCount, 2)
        t.ResetSession(true)
        eq(t.GetRunState().pendingCount, 2)
        t.AddLootedItem(gray, 9001, 1)
        zone(e, false)
        eq(t.GetRunHistory()[1].pendingCount, 3)
        eq(t.GetLifetimeStats().zones[1].capGph, nil)
        e.FireEvent("PLAYER_LOGOUT")
        local f, m = boot({ savedDB = e.HIVEFarmDB, now = e.state.now + 10 })
        setPrices(f)
        f.FireEvent("GET_ITEM_INFO_RECEIVED", 9001, false)
        f.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true)
        eq(m.Tracker.GetStats().pendingCount, 0)
        eq(m.Tracker.GetRunHistory()[1].pendingCount, 2)
        eq(m.Tracker.GetLifetimeStats().pendingCount, 2)
        f.FireEvent("ITEM_DATA_LOAD_RESULT", 12811, true)
        f.FireEvent("GET_ITEM_INFO_RECEIVED", 12811, true)
        local h = m.Tracker.GetRunHistory()[1]
        eq(h.copper, 195000)
        eq(h.confirmed, 5000)
        eq(h.pendingCount, 0)
        local st = m.Tracker.GetLifetimeStats()
        eq(st.gross, 195000)
        eq(st.pendingCount, 0)
        eq(st.zones[1].capGph, 975000)
        eq(st.zones[1].measuredRuns, 1)
        m.Tracker.ResetSession(false)
        eq(m.Tracker.GetLifetimeStats().gross, 195000)
    end)

    test("clearing stats does not revive pending lifetime prices or remove run history", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        zone(e, true)
        t.AddLootedItem(orb, 12811, 1)
        e.state.now = e.state.now + 300
        zone(e, false)
        t.ResetSession(false)
        t.RemoveLifetimeZone("inst:349")
        setPrices(e)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 12811, true)
        eq(t.GetLifetimeStats().gross, 0)
        eq(t.GetLifetimeStats().pendingCount, 0)
        eq(#t.GetLifetimeStats().zones, 0)
        eq(t.GetRunHistory()[1].copper, 95000)
    end)

    test("First gold, first loot or first combat after a portal belong to the new dungeon", function()
        for _, event in ipairs({ "CHAT_MSG_MONEY", "CHAT_MSG_LOOT", "PLAYER_REGEN_DISABLED" }) do
            local e, n = boot()
            setPrices(e)
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType = true, "party"
            e.state.instanceID, e.state.instanceName = 349, "Maraudon"
            local msg = event == "CHAT_MSG_LOOT" and e.LOOT_ITEM_SELF:format(gray) or "Ihr plündert 10 Gold."
            e.FireEvent(event, msg)
            eq(n.db.run.hadActivity, true)
            local amount = event == "CHAT_MSG_LOOT" and 5000 or (event == "CHAT_MSG_MONEY" and 100000 or 0)
            eq(n.Tracker.GetRunState().copper, amount)
            e.FireEvent("PLAYER_ENTERING_WORLD")
            e.state.now = e.state.now + 150
            zone(e, false)
            eq(n.Tracker.GetRunHistory()[1].copper, amount)
            eq(select(2, n.Lockouts.GetSlots()), 1)
        end
    end)

    test("Real money or loot during a manual pause excludes the partial run without changing totals", function()
        for _, money in ipairs({ true, false }) do
            local e, n = boot()
            setPrices(e)
            n.db.hud.dropAlert = false
            n.Tracker.StartSession()
            zone(e, true)
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
            e.state.now = e.state.now + 150
            n.Tracker.PauseSession()
            if money then e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
            else e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(gray)) end
            n.Tracker.StartSession()
            zone(e, false)
            eq(n.Tracker.GetStats().gross, 100000)
            eq(n.Tracker.GetRunHistory()[1].measured, false)
            eq(n.RunReview.Typical("349"), nil)
            eq(n.Tracker.GetLifetimeStats().zones[1].capGph, nil)
        end
    end)

    test("A long stay and reload with delayed zone data never start another instance", function()
        local e, n = boot()
        n.Tracker.StartSession()
        zone(e, true)
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
        e.state.now = e.state.now + 3800
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(select(2, n.Lockouts.GetSlots()), 1, "an occupied copy stays on the list after an hour")
        n.pendingReload = true
        e.FireEvent("PLAYER_LOGOUT")
        local f, m = boot({ savedDB = n.db, now = e.state.now + 23, skipWorld = true })
        eq(#m.Tracker.GetRunHistory(), 0)
        f.state.inInstance, f.state.instanceType = true, "party"
        f.state.instanceID, f.state.instanceName = 349, "Maraudon"
        f.FireEvent("PLAYER_ENTERING_WORLD")
        f.FireEvent("PLAYER_REGEN_DISABLED")
        eq(select(2, m.Lockouts.GetSlots()), 1, "reload must retain the same visit")
        eq(m.Tracker.GetRunState().elapsed, 3800)
        eq(m.Tracker.GetRunState().copper, 100000)
        eq(#m.Tracker.GetRunHistory(), 0)
        zone(f, false)
        eq(m.Tracker.GetRunHistory()[1].duration, 3800)
        f.state.now = f.state.now + 3599
        eq(select(4, m.Lockouts.GetSlots()), 1)
        f.state.now = f.state.now + 1
        eq(select(2, m.Lockouts.GetSlots()), 0)
    end)

    test("A parked character still owns live loot until New, including removals and fresh prices", function()
        for _, mode in ipairs({ "remove", "commit", "price" }) do
            local a, n = boot({ charName = "Mage", realm = "East" })
            setPrices(a)
            n.Tracker.StartSession()
            zone(a, true)
            n.Tracker.AddLootedItem(orb, 12811, 1)
            a.state.now = a.state.now + 150
            a.FireEvent("PLAYER_LOGOUT")
            local b, m = boot({ charName = "Bank", realm = "East", now = a.state.now + 20, savedDB = n.db })
            setPrices(b)
            if mode == "commit" then m.Tracker.ResetSession(true)
            elseif mode == "price" then m.Tracker.ToggleForceVendorItem(m.Tracker.ItemKey(orb, 12811)) end
            b.FireEvent("PLAYER_LOGOUT")
            local c, r = loginInside(b, "Mage", "East")
            if mode == "remove" then r.Tracker.RemoveItem(r.Tracker.ItemKey(orb, 12811)) end
            local amount = mode == "commit" and 95000 or mode == "price" and 10000 or 0
            eq(r.Tracker.GetRunState().copper, amount, mode)
            zone(c, false)
            eq(r.Tracker.GetRunHistory()[1].copper, amount)
            eq(r.Tracker.GetLifetimeStats().total, amount)
        end
    end)

    test("After wiping stats and consuming old drops, fresh identical loot counts again", function()
        for _, mode in ipairs({ "all", "zone", "partial" }) do
            local e, n = boot()
            setPrices(e)
            local t = n.Tracker
            t.StartSession()
            zone(e, true)
            t.AddLootedItem(gray, 9001, 2)
            if mode == "zone" then t.RemoveLifetimeZone("inst:349") else t.ResetLifetime() end
            local key = t.ItemKey(gray, 9001)
            if mode == "partial" then t.DecrementItem(key, 1) else t.RemoveItem(key) end
            eq(t.GetLifetimeStats().total, 0)
            t.AddLootedItem(gray, 9001, 1)
            eq(t.GetLifetimeStats().total, 5000, mode)
            t.ResetSession(false)
            eq(t.GetLifetimeStats().total, 5000, mode)
        end
    end)

    test("Missing and broken price data falls back to vendor without losing the item", function()
        for _, broken in ipairs({ "nan", "infinity", "number", "misconfigured", "exception" }) do
            local e, n = boot()
            setPrices(e)
            local v1 = e.Auctionator.API.v1
            if broken == "nan" then v1.GetAuctionPriceByItemLink = function() return 0/0 end
            elseif broken == "infinity" then v1.GetAuctionPriceByItemLink = function() return math.huge end
            elseif broken == "number" then e.Auctionator.API = 42; e.state.items[12811].sellPrice = 0
            elseif broken == "misconfigured" then e.Auctionator.API.v1 = 1; e.state.items[12811].sellPrice = 0
            else v1.GetAuctionPriceByItemLink = function() error("unknown price") end end
            n.Tracker.StartSession()
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(orb))
            eq(#n.Tracker.GetSortedItems(), 1, broken)
            eq(n.Tracker.GetStats().gross, e.state.items[12811].sellPrice, broken)
        end
    end)

    test("0.9.7 retains legacy history, bests and slots without inventing measured runs", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        zone(e, true)
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
        e.state.now = e.state.now + 180
        zone(e, false)
        e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
        zone(e, true)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.FireEvent("PLAYER_LOGOUT")
        -- Old alt logins could close the timer while the character was still inside.
        n.db.run = nil
        local old = n.db.runHistory[1]
        old.measured, old.confirmed, old.owner = nil, nil, nil
        local z = n.db.lifetime.zones["inst:349"]
        z.measuredRuns, z.measuredSec, z.measuredCopper = nil, nil, nil
        local f, m = loginInside(e)
        eq(m.Tracker.GetRunState().active, true)
        eq(m.Tracker.GetRunHistory()[1].measured, nil)
        eq(m.Tracker.GetBestRuns()[1].bestSec, 180)
        eq(m.Tracker.GetLifetimeStats().zones[1].capGph, nil)
        f.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
        eq(select(2, m.Lockouts.GetSlots()), 2)
        f.state.now = f.state.now + 240
        zone(f, false)
        local stats = m.Tracker.GetLifetimeStats()
        eq(stats.gross, 60000)
        eq(stats.zones[1].runs, 2)
        eq(stats.zones[1].measuredRuns, 1)
        eq(stats.zones[1].capGph, 50000)
    end)

    test("RUN_FINISHED fires once and removing one spot excludes only that history", function()
        local e, n = boot()
        local t = n.Tracker
        local finished = {}
        n.On("RUN_FINISHED", function(rec) finished[#finished + 1] = rec end)
        t.StartSession()
        t.StartRun(349, "Maraudon")
        t.MarkRunActivity()
        t.FinishRun(e.state.now + 45)
        t.StartRun(329, "Stratholme")
        t.MarkRunActivity()
        t.FinishRun(e.state.now + 30)
        t.StartRun(329, "Stratholme")
        t.FinishRun(e.state.now + 10)
        eq(#finished, 2)
        eq(finished[2], t.GetRunHistory()[1])
        eq(t.RemoveLifetimeZone("inst:349"), true)
        eq(finished[1].excludedFromStats, true)
        eq(finished[2].excludedFromStats, nil)
        t.ResetLifetime()
        eq(finished[2].excludedFromStats, true)
        eq(#t.GetRunHistory(), 2)
    end)

    test("cold cache on reload keeps previously valued stacks until the new price is known", function()
        local e, n = boot()
        setPrices(e)
        n.Tracker.StartSession()
        n.Tracker.AddLootedItem(orb, 12811, 1)
        e.FireEvent("PLAYER_LOGOUT")
        local f, m = boot({ savedDB = e.HIVEFarmDB, now = e.state.now + 10 })
        m.Tracker.AddLootedItem(orb, 12811, 1)
        eq(m.Tracker.GetStats().ahEstCopper, 190000)
        setPrices(f)
        f.Auctionator = nil
        f.FireEvent("GET_ITEM_INFO_RECEIVED", 12811, true)
        eq(m.Tracker.GetStats().confirmed, 20000)
        eq(m.Tracker.GetStats().ahEstCopper, 0)
    end)

    test("portal loading screen publishes the exit before the finished-run recap", function()
        local e, n = boot()
        local unreset
        n.On("RUN_FINISHED", function() unreset = n.Lockouts.HasUnresetInstance() end)
        n.Tracker.StartSession()
        zone(e, true)
        e.FireEvent("LOOT_OPENED", true, false)
        e.state.now = e.state.now + 180
        e.state.inInstance = false
        e.state.instanceType = "none"
        e.FireEvent("PLAYER_ENTERING_WORLD")
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        eq(unreset, true)
        eq(#n.Tracker.GetRunHistory(), 1)
        eq(n.Tracker.GetRunHistory()[1].measured, true)
        eq(n.Tracker.GetRunHistory()[1].copper, 0)
    end)
end
