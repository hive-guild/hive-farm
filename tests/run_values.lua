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
    test("Same copy updates one run, one route and one sample even after a short first stay", function()
        for _, sec in ipairs({ 300, 15 }) do
            local e, n = boot()
            local t = n.Tracker
            t.StartSession()
            for boss = 11, 12 do
                zone(e, true)
                e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
                e.FireEvent("BOSS_KILL", boss, "Boss " .. boss)
                e.state.now = e.state.now + (boss == 11 and sec or 600 - sec)
                if boss == 12 then
                    eq(t.GetRunState().elapsed, 600)
                    eq(t.GetRunState().copper, 200000)
                end
                zone(e, false)
                e.state.now = e.state.now + 20
            end
            eq(#n.db.runHistory, 1)
            local h, z = n.db.runHistory[1], n.db.lifetime.zones["inst:349"]
            eq(h.duration, 600)
            eq(h.copper, 200000)
            eq(h.delta, nil)
            eq(t.HasPBFlash(), false)
            eq(#z.samples, 1)
            eq(z.samples[1].copper, 200000)
            eq(z.measuredSec, 600)
            eq(z.runSec, 600)
            eq(z.runs, 1)
            eq(t.GetStats().runsCompleted, 1)
            eq(t.GetStats().elapsed, 600)
            eq(t.GetLifetimeStats().zones[1].capGph, 1000000)
            eq(#n.db.bestRuns["349"].runs, 1)
            eq(n.db.bestRuns["349"].runs[1].bosses, "11,12")
            eq(t.GetBestRuns()[1].bestSec, 600)
            e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
            zone(e, true)
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
            e.state.now = e.state.now + 100
            zone(e, false)
            eq(#n.db.runHistory, 2)
            eq(n.db.runHistory[1].duration, 100)
            eq(z.measuredRuns, 2)
        end
    end)

    test("An auto-started session waits for the map before booking the first coins, loot and boss", function()
        for _, mode in ipairs({ "confirmed", "denied", "outside" }) do
            local e, n = boot({ locale = "enUS" })
            setPrices(e)
            n.db.hud.autoStart = true
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 0
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 10 Gold.")
            e.FireEvent("BOSS_KILL", 11, "Boss")
            e.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. gray .. ".")
            eq(n.Tracker.GetStats().gross, 0)
            e.state.now = e.state.now + 5
            if mode == "confirmed" then
                zone(e, true)
                e.FireEvent("CHAT_MSG_MONEY", "You loot 10 Gold.")
                eq(n.Tracker.GetStats().rawCopper, 200000)
                eq(n.Tracker.GetStats().gross, 205000)
                eq(n.Tracker.GetStats().elapsed, 5)
                eq(n.Tracker.GetRunState().copper, 205000)
                eq(n.Tracker.GetRunState().measured, true)
                eq(n.db.run.bosses[11], "Boss")
                eq(n.Tracker.GetLifetimeStats().zones[1].elapsed, 5)
            else
                if mode == "denied" then e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES) end
                zone(e, false)
                zone(e, true)
                eq(n.Tracker.GetStats().gross, 0)
                eq(n.db.run.bosses, nil)
            end
        end
    end)

    test("Auto-start counts from the door and rejects a conflicting or unconfirmed origin", function()
        for _, mode in ipairs({ "slow", "quiet", "raid", "unknown", "different", "secret" }) do
            local e, n = boot({ locale = "enUS" })
            n.db.hud.autoStart = true
            e.state.inInstance, e.state.instanceID = true, 0
            e.state.instanceType = mode == "raid" and "raid" or mode == "unknown" and "" or "party"
            e.state.instanceName = mode == "different" and "Zul'Farrak" or ""
            if mode == "secret" then e.state.secretValues.party = true end
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.state.now = e.state.now + 3
            if mode ~= "quiet" then
                e.FireEvent("CHAT_MSG_MONEY", "You loot 10 Gold.")
                e.FireEvent("ENCOUNTER_END", 11, "Boss 11", 1, 5, 1)
            end
            e.state.now = e.state.now + 2
            e.state.secretValues.party = nil
            zone(e, true)
            eq(n.Tracker.GetStats().elapsed, (mode == "slow" or mode == "quiet") and 5 or 0, mode)
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.FireEvent("BOSS_KILL", 12, "Boss 12")
            eq(n.Tracker.GetStats().gross, mode == "slow" and 110000 or 10000, mode)
            eq(n.db.run.bosses[11], mode == "slow" and "Boss 11" or nil, mode)
            eq(n.db.run.bosses[12], "Boss 12")
        end
    end)

    test("A quiet return adds time once and cannot permanently displace the old full route", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        n.db.bestRuns["349"] = { key = "349", bestSec = 750, count = 8, totalSec = 6800 }
        for _, sec in ipairs({790, 800}) do
            e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
            zone(e, true)
            for i = 11, 12 do e.FireEvent("BOSS_KILL", i, "Boss") end
            e.state.now = e.state.now + sec
            zone(e, false)
        end
        eq(t.GetBestRuns()[1].bestSec, 790)
        zone(e, true)
        e.state.now = e.state.now + 40
        zone(e, false)
        eq(n.db.runHistory[1].duration, 840)
        zone(e, true)
        for i = 13, 16 do e.FireEvent("BOSS_KILL", i, "Boss") end
        e.state.now = e.state.now + 360
        zone(e, false)
        eq(n.db.runHistory[1].duration, 1200)
        eq(#n.db.runHistory, 2)
        eq(t.GetBestRuns()[1].bestSec, 750)
        eq(t.GetLifetimeStats().zones[1].measuredSec, 1990)
        zone(e, true)
        e.state.now = e.state.now + 3
        e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
        zone(e, false)
        eq(n.db.runHistory[1].duration, 1200, "a refused return adds no time")
        eq(t.GetStats().elapsed, 1990)
        eq(t.GetLifetimeStats().zones[1].elapsed, 1990)
    end)

    test("Refusals start their grace period on confirmation and only undo automatic time", function()
        for _, mode in ipairs({ "fresh", "auto", "manual", "active", "continuous", "slow", "late", "partial",
            "restBefore", "restAfter", "fromRest" }) do
            local e, n = boot({ locale = "enUS" })
            local t = n.Tracker
            local late = mode == "late" or mode == "partial" or mode == "restAfter" or mode == "restBefore"
            n.db.hud.autoStart = true
            n.db.hud.autoPauseIdle = mode ~= "continuous"
            if mode ~= "fresh" then
                zone(e, true)
                e.FireEvent("CHAT_MSG_MONEY", "You loot 10 Gold.")
                e.state.now = e.state.now + (mode == "partial" and 28 or 300)
                zone(e, false)
                e.state.now = e.state.now + 20
                if mode == "manual" then t.StartSession() end
                if mode == "fromRest" then
                    e.state.resting = true
                    e.FireEvent("PLAYER_UPDATE_RESTING")
                    e.state.resting = false
                end
            end
            if mode == "fresh" or mode == "slow" then
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 0
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                e.state.now = e.state.now + 12
            end
            zone(e, true)
            if mode == "active" then e.FireEvent("PLAYER_REGEN_DISABLED") end
            e.state.now = e.state.now + 3
            if mode == "restBefore" then e.state.resting = true end
            if late then zone(e, false) end
            if mode == "restAfter" then
                e.state.resting = true
                e.FireEvent("PLAYER_UPDATE_RESTING")
            end
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            t.CheckIdleAutoPause()
            e.state.now = e.state.now + 1
            zone(e, false)
            local want = mode == "fresh" and 0 or mode == "partial" and 28 or mode == "continuous" and 324
                or (mode == "active" or mode == "manual") and 304 or 300
            eq(#n.db.lockouts, mode == "fresh" and 0 or 1, mode)
            eq(t.GetStats().elapsed, want, mode)
            local st = t.GetLifetimeStats()
            eq(st.elapsed, want, mode)
            if mode == "fresh" then
                eq(t.GetSessionDotState(), "ready")
                eq(#n.db.runHistory, 0)
            elseif mode == "partial" then
                eq(#n.db.runHistory, 0)
                eq(#t.GetBestRuns(), 0)
                eq(t.GetStats().runsCompleted, 0)
                eq(n.db.lockouts[1].partial.duration, 28)
            else
                eq(st.zones[1].elapsed, math.min(304, want), mode)
                eq(n.db.runHistory[1].duration, mode == "active" and 304 or 300, mode)
                eq(st.zones[1].measuredSec, n.db.runHistory[1].duration)
                eq(t.GetBestRuns()[1].bestSec, n.db.runHistory[1].duration)
            end
        end
    end)

    test("A late refusal restores the original median decision across the cutoff", function()
        for _, sec in ipairs({ 395, 398, 400 }) do
            local e, n = boot()
            local t = n.Tracker
            t.StartSession()
            for _, duration in ipairs({ 800, 800, 800, sec }) do
                e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
                zone(e, true)
                e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
                e.state.now = e.state.now + duration
                zone(e, false)
            end
            eq(n.Routes.Status(n.db.runHistory[1]), sec >= 400 and "best" or "short")
            e.state.now = e.state.now + 20
            zone(e, true)
            e.state.now = e.state.now + 3
            zone(e, false)
            e.state.now = e.state.now + 1
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.Routes.Status(n.db.runHistory[1]), sec >= 400 and "best" or "short", sec)
            eq(t.GetBestRuns()[1].bestSec, sec >= 400 and sec or 800)
            eq(t.GetBestRuns()[1].count, sec >= 400 and 4 or 3)
            eq(t.GetStats().elapsed, 2400 + sec)
            eq(t.HasPBFlash(), false)
        end
    end)

    test("A refusal preserves a manual exclusion without admitting the bounced run", function()
        for _, clicked in ipairs({ 1, 2 }) do
            local e, n = boot()
            local t = n.Tracker
            t.StartSession()
            for _, sec in ipairs({800, 800, 800, 800, 398}) do
                e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
                zone(e, true)
                e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
                e.state.now = e.state.now + sec
                zone(e, false)
            end
            e.state.now = e.state.now + 20
            zone(e, true)
            e.state.now = e.state.now + 3
            zone(e, false)
            e.state.now = e.state.now + 1
            local h = n.db.runHistory
            eq(t.ToggleRunSkipped(h[clicked]), true)
            e.state.now = e.state.now + 1
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.Routes.Status(h[clicked]), "skip")
            eq(h[1].duration, 398)
            eq(t.GetBestRuns()[1].bestSec, 800)
            eq(t.GetBestRuns()[1].count, clicked == 1 and 4 or 3)
            eq(t.ToggleRunSkipped(h[clicked]), true)
            eq(n.Routes.Status(h[1]), "short")
            eq(t.GetBestRuns()[1].count, 4)
        end
    end)

    test("A late refusal at 30 seconds cannot evict an older run or median sample", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        for i = 1, 21 do
            e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
            zone(e, true)
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. i .. " Gold.")
            e.state.now = e.state.now + (i == 21 and 28 or 800)
            zone(e, false)
        end
        local oldest = n.db.runHistory[20]
        local z = n.db.lifetime.zones["inst:349"]
        local tail = z.samples[5]
        zone(e, true)
        e.state.now = e.state.now + 3
        zone(e, false)
        e.state.now = e.state.now + 1
        e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
        eq(n.db.runHistory[20], oldest)
        eq(z.samples[5], tail)
        eq(t.GetBestRuns()[1].count, 20)
        eq(t.GetStats().runsCompleted, 20)
        eq(t.GetStats().elapsed, 16028)
    end)

    test("Zero vendor value still waits for the market after late item data", function()
        for _, timing in ipairs({ "before", "after" }) do
            local e, n = boot()
            local rune = "|cff1eff00|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r"
            n.db.prices.demonicRuneAsDarkRune = true
            local price
            e.TSM_API = { GetCustomPriceValue = function(src, id)
                if src == "DBMinBuyout" and id == "i:20520" then return price end
            end }
            local t = n.Tracker
            t.StartSession()
            zone(e, true)
            e.state.now = e.state.now + 299
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(rune))
            e.state.now = e.state.now + 1
            zone(e, false)
            eq(n.db.runHistory[1].pendingCount, 1)
            e.state.now = e.state.now + 5
            if timing == "after" then zone(e, true) end
            e.state.items[12662] = { name = "Demonic Rune", link = rune, quality = 2, sellPrice = 0, bindType = 1 }
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 12662, true)
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 12662, true)
            eq(n.db.runHistory[1].pendingCount, 0)
            if timing == "before" then zone(e, true) end
            e.state.now = e.state.now + 120
            price = 100000
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(rune))
            eq(t.GetStats().gross, 200000)
            eq(t.GetRunState().copper, 200000, timing)
            e.state.now = e.state.now + 180
            zone(e, false)
            eq(n.db.runHistory[1].copper, 200000)
            eq(n.db.lifetime.zones["inst:349"].samples[1].copper, 200000)
            eq(t.GetLifetimeStats().zones[1].capGph, 1000000)
            assert(t.FormatShareText("run"):find("20g", 1, true))
        end
    end)

    test("A returning visit settles just the open quote in the same session", function()
        for _, mode in ipairs({ "drop", "reload", "new", "priced", "callback", "secret", "vendor" }) do
            local e, n = boot()
            local price = mode == "priced" and 50000 or nil
            local function setup()
                setPrices(e)
                e.Auctionator = nil
                e.TSM_API = { GetCustomPriceValue = function(src) if src == "DBMinBuyout" then return price end end }
            end
            setup()
            n.Tracker.StartSession()
            zone(e, true)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(orb))
            e.state.now = e.state.now + 300
            zone(e, false)
            if mode == "new" then n.Tracker.ResetSession(true) end
            e.state.now = e.state.now + 5
            zone(e, true)
            if mode == "reload" then
                e.C_UI.Reload()
                e.FireEvent("PLAYER_LOGOUT")
                e, n = loginInside(e)
                setup()
            end
            local t = n.Tracker
            price = 100000
            if mode == "secret" then e.state.secretValues[price] = true end
            if mode == "vendor" then assert(t.SetItemRule(t.ItemKey(orb, 12811), 12811, "vendor", nil, false, orb)) end
            if mode == "callback" or mode == "priced" then
                n.Prices.InvalidateCache()
                n.Emit("PRICES_UPDATED")
            end
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(orb))
            local want = (mode == "vendor" or mode == "secret") and 20000 or mode == "new" and 105000
                or mode == "priced" and 142500 or 190000
            eq(t.GetRunState().copper, want, mode)
            eq(t.GetStats().gross, mode == "new" and 95000 or mode == "priced" and 190000 or want, mode)
            assert(t.FormatShareText("run"):find(n.FormatGold(want, true), 1, true), mode)
            e.state.now = e.state.now + 300
            zone(e, false)
            eq(n.db.runHistory[1].copper, want, mode)
            eq(n.db.runHistory[1].confirmed, (mode == "vendor" or mode == "secret") and 20000
                or mode == "new" and 10000 or 0, mode)
            eq(t.GetLifetimeStats().zones[1].capGph, want * 5, mode)
            eq(n.db.lifetime.zones["inst:349"].samples[1].copper, want)
            price = 300000
            n.Prices.InvalidateCache()
            n.Emit("PRICES_UPDATED")
            eq(n.db.runHistory[1].copper, want, mode)
        end
    end)

    test("A retry only clears the missing price of the exact item variant", function()
        local e, n = boot()
        local a = "|cff1eff00|Hitem:6604::::::::60::::1:12721:::|h[Boots of the Monkey]|h|r"
        local b = "|cff1eff00|Hitem:6604::::::::60::::1:12722:::|h[Boots of the Whale]|h|r"
        e.state.items[6604] = { link = a, name = "Boots", quality = 2, sellPrice = 4000, classID = 4, bindType = 2 }
        local quote
        e.NaowhForever = {
            AuctionPrice = function() return 8000, e.state.now end,
            AuctionSuffixPrice = function(_, link) if link == a then return quote, e.state.now end end,
        }
        local t = n.Tracker
        t.StartSession()
        zone(e, true)
        for _, link in ipairs({ a, b }) do e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link)) end
        eq(t.GetStats().gross, 15200)
        e.state.now = e.state.now + 120
        zone(e, false)
        zone(e, true)
        quote = 60000
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(a))
        eq(t.GetRunState().copper, 121600)
        eq(t.GetStats().gross, 121600)
        eq(n.Prices.GetQuote(b, 6604).hasQuote, false)
        t.ResetSession()
        eq(n.db.sessionLog[1].pending, 1)
    end)

    test("Missing Dark Rune prices retry without deducting a seller fee", function()
        local e, n = boot()
        local rune = "|cff1eff00|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r"
        e.state.items[12662] = { name = "Demonic Rune", link = rune, quality = 2, sellPrice = 0, bindType = 1 }
        n.db.prices.demonicRuneAsDarkRune = true
        local price
        e.TSM_API = { GetCustomPriceValue = function(src, id)
            if src == "DBMinBuyout" and id == "i:20520" then return price end
        end }
        local t = n.Tracker
        t.StartSession()
        t.AddLootedItem(rune, 12662, 1)
        eq(t.CanShare(), true)
        assert(t.FormatShareText("session"):find(n.L.PRICE_OPEN, 1, true))
        e.state.now = e.state.now + 120
        price = 100000
        t.AddLootedItem(rune, 12662, 1)
        eq(t.GetStats().gross, 200000)
        t.ResetSession()
        eq(n.db.sessionLog[1].pending, 0)
    end)

    test("An absent auction price expires on the next matching drop, never on a clock tick", function()
        local e, n = boot()
        setPrices(e)
        e.Auctionator = nil
        local price, calls = nil, 0
        e.TSM_API = {
            ToItemString = function() return "i:12811" end,
            IsCustomPriceValid = function() return true end,
            GetCustomPriceValue = function(src)
                if src == "DBMinBuyout" then calls = calls + 1; return price end
            end,
        }
        local t = n.Tracker
        t.StartSession()
        t.AddLootedItem(orb, 12811, 1)
        eq(t.GetStats().gross, 10000)
        local before = calls
        price = 100000
        e.state.now = e.state.now + 120
        for _, timer in ipairs(e.state.tickers) do timer.cb() end
        eq(calls, before)
        t.AddLootedItem(orb, 12811, 1)
        eq(t.GetStats().gross, 190000)
        eq(t.GetStats().recent[2].totalValue, 95000)
        t.ResetSession()
        price = 500000
        n.Prices.InvalidateCache()
        n.Emit("PRICES_UPDATED")
        eq(n.db.sessionLog[1].copper, 190000)
        eq(t.GetLifetimeStats().gross, 190000)
    end)

    test("Revisits preserve prior prices, session boundaries and deliberate exclusions", function()
        for _, mode in ipairs({ "new", "skip", "best", "zone", "history", "pending", "late" }) do
            local e, n = boot()
            local t = n.Tracker
            t.StartSession()
            zone(e, true)
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
            if mode == "pending" then t.AddLootedItem(orb, 12811, 1) end
            e.state.now = e.state.now + 300
            if mode == "late" then
                e.GetLootRollItemLink = function() return orb end
                e.FireEvent("START_LOOT_ROLL", 45, 60000)
            end
            zone(e, false)
            local h = n.db.runHistory[1]
            if mode == "skip" then t.ToggleRunSkipped(h) end
            if mode == "best" then t.ClearBestRun("349") end
            if mode == "zone" then t.RemoveLifetimeZone("inst:349") end
            if mode == "history" then t.ClearRunHistory() end
            if mode == "new" then t.ResetSession(true) end
            e.state.now = e.state.now + 5
            zone(e, true)
            eq(t.GetRunState().pb, nil, mode)
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 3 Gold.")
            if mode == "late" then
                e.FireEvent("LOOT_ITEM_ROLL_WON", orb, 1, 1, 99, false)
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(orb))
            end
            e.state.now = e.state.now + 45
            zone(e, false)
            setPrices(e)
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 12811, true)
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 12811, true)
            eq(#n.db.runHistory, mode == "history" and 0 or 1)
            local value = (mode == "late" or mode == "pending") and 175000 or 80000
            if mode ~= "history" then
                h = n.db.runHistory[1]
                eq(h.duration, 345, mode)
                eq(h.copper, value, mode)
                eq(h.isNewPB, false, mode)
                eq(h.pendingCount, 0)
            end
            if mode == "skip" then
                eq(n.Routes.Status(h), "skip")
                t.ToggleRunSkipped(h)
                eq(t.GetBestRuns()[1].bestSec, 345)
            elseif mode == "best" then eq(#t.GetBestRuns(), 0) end
            local z = t.GetLifetimeStats().zones[1]
            if mode == "zone" then
                eq(z.total, 30000)
                eq(z.capGph, nil)
                eq(n.RunReview.Typical("349"), nil)
            elseif mode ~= "history" then
                eq(z.measuredRuns, 1)
                eq(z.measuredCopper, value)
                eq(z.measuredSec, 345)
                eq(n.RunReview.Typical("349").n, 1)
            end
            if mode == "new" then
                eq(t.GetStats().runsCompleted, 0)
                eq(n.db.sessionLog[1].runs, 1)
                eq(t.GetStats().gross, 30000)
            end
        end
    end)

    test("The archived amount stays marked when the provider or the item is still loading", function()
        for _, kind in ipairs({ "market", "metadata", "vendor" }) do
            local e, n = boot()
            if kind ~= "metadata" then setPrices(e) end
            e.Auctionator = nil
            if kind == "market" then e.TSM_API = { GetCustomPriceValue = function() return nil end } end
            local t = n.Tracker
            t.StartSession()
            t.AddLootedItem(orb, 12811, 1)
            e.state.now = e.state.now + 5
            local open = kind ~= "vendor"
            eq(t.FormatShareText("session"):find(n.L.PRICE_OPEN, 1, true) ~= nil, open)
            t.ResetSession()
            local log = n.db.sessionLog[1]
            eq(log.pending, open and 1 or 0)
            setPrices(e)
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 12811, true)
            eq(log.copper, kind == "metadata" and 0 or 10000)
            eq(t.FormatShareText("log", nil, log):find(n.L.PRICE_OPEN, 1, true) ~= nil, open)
        end
    end)

end
