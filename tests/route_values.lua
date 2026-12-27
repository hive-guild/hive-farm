return function(test, eq, boot)
    local zf = "Zul'Farrak"
    local function portal(e, inside)
        e.state.inInstance, e.state.instanceType = inside, inside and "party" or "none"
        e.state.instanceID, e.state.instanceName = inside and 209 or 0, inside and (e.GetLocale() == "koKR" and "줄파락" or zf) or ""
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
    end
    local function reset(e)
        e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format(e.GetLocale() == "koKR" and "줄파락" or zf))
    end
    local function lap(e, bosses, seconds, gold, finish)
        portal(e, true)
        for i = 1, bosses do e.FireEvent("BOSS_KILL", i, "Boss " .. i) end
        e.FireEvent("CHAT_MSG_MONEY", (e.GetLocale() == "deDE" and "Ihr plündert %d Gold." or e.GetLocale() == "koKR" and "획득: %d골드" or "You loot %d Gold"):format(gold))
        e.state.now = e.state.now + seconds
        if finish then finish() end
        portal(e, false)
    end
    local function runs(locale)
        local e, n = boot({ locale = locale or "deDE" })
        n.Tracker.StartSession()
        for i = 1, 3 do
            lap(e, 6, 900, 16)
            reset(e)
            if i == 2 then
                local full = n.RouteValues.Rows("209")[1]
                eq(full.n, 2)
                eq(full.copper, nil)
                e.state.now = e.state.now + 4000
            end
        end
        for i = 1, 3 do
            lap(e, 2, 360, 9)
            if i < 3 then reset(e) end
        end
        return e, n
    end

    test("Zul'Farrak compares matched routes only at a confirmed fresh door", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n = runs(locale)
            local rows = n.RouteValues.Rows("209")
            eq(#rows, 2)
            eq(rows[1].active, 640000)
            eq(rows[1].cap, 640000)
            eq(rows[2].active, 900000)
            eq(rows[2].cap, 450000)
            eq(rows[2].safe, 90000)
            eq(rows[2].est, 0)
            local now = e.state.now
            eq(n.Lockouts.Forecast(now), nil)
            e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_FAILED:format(locale == "koKR" and "줄파락" or zf))
            eq(n.Lockouts.Forecast(now), nil)
            reset(e)
            local list, count = n.Lockouts.GetSlots()
            eq(count, 4)
            for _, case in ipairs({ {13, 7, 0, 2}, {3, 0, 0, 9}, {18, 12, 3, 0} }) do
                list[1].lastAt = now - 3600 + case[1] * 60
                list[1].time = list[1].lastAt - 900
                local f = assert(n.Lockouts.Forecast(now))
                eq(f.extra, 70000)
                eq(f.shortWait, case[2] * 60)
                eq(f.longWait, case[3] * 60)
                eq(f.delay, case[4] * 60)
                n.Lockouts.ShowLockoutTooltip(e.UIParent)
                local text = table.concat(e.GameTooltip.lines, "\n")
                assert(text:find("7g", 1, true), text)
                assert(text:find(n.RouteValues.Label(rows[1]), 1, true), text)
            end
            eq(n.RouteValues.Compare("209", nil), nil)
            eq(n.Lockouts.Forecast(now + 61), nil)
            local last = list[4]
            last.owner = "Other"
            eq(n.Lockouts.Forecast(now), nil)
            last.owner = n.CharKey()
            list[4] = nil
            eq(n.Lockouts.Forecast(now), nil)
            list[4] = last
            e.FireEvent("CHAT_MSG_SYSTEM", e.ERR_TOO_MANY_INSTANCES)
            eq(n.Lockouts.Forecast(now), nil)
            assert(not e.GameTooltip:IsOwned(e.UIParent), "a refusal must dismiss the open comparison")
            n.Lockouts.ShowLockoutTooltip(e.UIParent)
            assert(not table.concat(e.GameTooltip.lines):find("7g", 1, true))
        end
    end)

    test("A Korean reset failure clears an existing last-entry forecast", function()
        local e, n = runs("koKR")
        reset(e)
        assert(n.Lockouts.Forecast(e.state.now))
        e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_FAILED:format("줄파락"))
        eq(n.Lockouts.Forecast(e.state.now), nil)
    end)

    test("Route medians use per-run rates and keep the latest five apart from best times", function()
        local e, n = runs()
        for _, v in ipairs({ {300, 1}, {600, 5}, {900, 6}, {1200, 3}, {1500, 10} }) do
            reset(e)
            lap(e, 6, v[1], v[2])
        end
        local r = n.RouteValues.Rows("209")[1]
        eq(r.n, 5)
        eq(r.active, 240000)
        eq(r.cap, 240000)
        eq(r.copper, 50000)
        eq(r.sec, 900)
        assert(n.Tracker.ToggleRunSkipped(n.db.runHistory[1]))
        eq(n.RouteValues.Rows("209")[1].n, 5)
        portal(e, true)
        eq(n.RouteValues.Rows("209")[1].n, 4)
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
        e.state.now = e.state.now + 60
        portal(e, false)
        r = n.RouteValues.Rows("209")[1]
        eq(r.n, 5)
        eq(r.samples[1].sec, 1560)
        eq(r.samples[1].copper, 150000)
        n.Tracker.ResetLifetime()
        eq(n.RouteValues.Rows("209")[1].n, 0)
    end)

    test("Late roll and item data complete the original route once, even after another reset", function()
        local e, n = runs()
        local link = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
        e.GetLootRollItemLink = function() return link end
        reset(e)
        lap(e, 2, 360, 5, function() e.FireEvent("START_LOOT_ROLL", 45, 60000) end)
        reset(e)
        eq(n.RouteValues.Rows("209")[2].n, 3)
        e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        eq(n.RouteValues.Rows("209")[2].n, 3)
        e.state.items[12811] = { name = "Righteous Orb", link = link, quality = 1, sellPrice = 10000 }
        e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100000 end } } }
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 12811, true)
        e.FireEvent("GET_ITEM_INFO_RECEIVED", 12811, true)
        local r = n.RouteValues.Rows("209")[2]
        eq(r.n, 4)
        eq(r.samples[1].copper, 145000)
        eq(r.samples[1].confirmed, 50000)
        eq(r.star, "*")
    end)

    test("A missing quote completes a route once without rewriting the exit receipt", function()
        local e, n = runs()
        local link = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
        local price
        e.state.items[12811] = { name = "Righteous Orb", link = link, quality = 1, sellPrice = 10000 }
        e.TSM_API = { GetCustomPriceValue = function(src) if src == "DBMinBuyout" then return price end end }
        reset(e)
        lap(e, 2, 360, 5, function() e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link)) end)
        eq(n.RouteValues.Rows("209")[2].n, 3)
        for _, p in ipairs({ 100000, 300000 }) do
            price = p
            n.Prices.InvalidateCache()
            n.Emit("PRICES_UPDATED")
            local row = n.RouteValues.Rows("209")[2]
            eq(row.n, 4)
            eq(row.samples[1].copper, 145000)
            eq(n.db.runHistory[1].copper, 60000)
        end
        lap(e, 2, 60, 2)
        eq(n.RouteValues.Rows("209")[2].samples[1].copper, 165000, "a return must keep the first quote")
    end)

    test("A lost roll settles once, but a win with no loot line stays open", function()
        for _, won in ipairs({ false, true }) do
            local e, n = runs()
            local link = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
            e.GetLootRollItemLink = function() return link end
            reset(e)
            lap(e, 2, 360, 5, function() e.FireEvent("START_LOOT_ROLL", 45, 60000) end)
            if won then e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false) end
            eq(n.RouteValues.Rows("209")[2].n, 3)
            e.state.now = e.state.now + 65
            for _, timer in ipairs(e.state.timers) do
                if timer.delay == 64 then timer.cb(); timer.cb() end
            end
            eq(n.RouteValues.Rows("209")[2].n, won and 3 or 4)
        end
    end)

    test("An incomplete return withdraws the whole visit from the comparison", function()
        local e, n = runs()
        portal(e, true)
        n.Tracker.PauseSession()
        e.FireEvent("PLAYER_REGEN_DISABLED")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 90
        portal(e, false)
        eq(n.RouteValues.Rows("209")[2].n, 2)
        eq(n.RouteValues.Compare("209", 780), nil)
    end)

    test("Bossless and overlapping routes stay separate and ambiguous wings get no forecast", function()
        local e, n = runs()
        for _ = 1, 3 do
            reset(e)
            lap(e, 0, 360, 4)
            reset(e)
            lap(e, 1, 380, 7, function() e.FireEvent("BOSS_KILL", 7, "Other boss") end)
        end
        local rows = n.RouteValues.Rows("209")
        eq(#rows, 4)
        eq(rows[2].copper, 90000)
        eq(rows[3].copper, 70000)
        eq(rows[4].copper, 40000)
        eq(n.RouteValues.Compare("209", 780), nil)
        for _ = 1, 24 do
            reset(e)
            lap(e, 6, 900, 16)
        end
        eq(#n.db.lifetime.zones["inst:209"].routeBook, 14)
        eq(n.RouteValues.Rows("209")[2].n, 3)
    end)

    test("Old dungeon medians and unmeasured visits never acquire a route value", function()
        local e, n = runs()
        local z = n.db.lifetime.zones["inst:209"]
        z.routeBook = nil
        for _, h in ipairs(n.db.runHistory) do h.routeMeasured = nil end
        eq(n.RouteValues.Rows("209")[1].n, 0)
        assert(n.RunReview.Typical("209").typical)
        reset(e)
        n.Tracker.PauseSession()
        lap(e, 6, 900, 8)
        eq(n.RouteValues.Rows("209")[1].n, 0)
        eq(n.RouteValues.Compare("209", 780), nil)
    end)

    test("A shortened roll timer cannot overwrite a longer visit or resurrect cleared stats", function()
        for _, mode in ipairs({ "return", "prune", "new", "clear", "history" }) do
            local e, n = runs()
            e.GetLootRollItemLink = function() return "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r" end
            reset(e)
            lap(e, 2, 360, 5, function() e.FireEvent("START_LOOT_ROLL", 45, 60000, 123) end)
            e.FireEvent("LOOT_ROLLS_COMPLETE", 123)
            if mode == "new" then n.Tracker.NewSession()
            elseif mode == "clear" then n.Tracker.ResetLifetime()
            elseif mode == "history" then n.Tracker.ClearRunHistory()
            else
                portal(e, true)
                e.state.now = e.state.now + 10
                if mode == "prune" then n.Tracker.AwaitingLoot(n.db.session) end
                e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 2 Gold.")
                portal(e, false)
            end
            local expected = mode == "clear" and 0 or (mode == "return" or mode == "prune") and 4 or 3
            eq(n.RouteValues.Rows("209")[2].n, expected, mode)
            e.state.now = e.state.now + 65
            for _, timer in ipairs(e.state.timers) do
                if timer.delay == 64 or timer.delay == 4 then timer.cb() end
            end
            local r = n.RouteValues.Rows("209")[2]
            eq(r.n, expected, mode)
            if expected == 4 then
                eq(r.samples[1].sec, 370)
                eq(r.samples[1].copper, 70000)
            end
        end
    end)

    test("Cancelled rolls release only unwon loot before the next leg of a visit", function()
        for _, event in ipairs({ "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS" }) do
            for _, won in ipairs({ false, true }) do
                local e, n = runs()
                local link = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
                e.GetLootRollItemLink = function() return link end
                reset(e)
                lap(e, 2, 360, 5, function() e.FireEvent("START_LOOT_ROLL", 45, 60000) end)
                if won then e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false) end
                if event == "CANCEL_LOOT_ROLL" then e.FireEvent(event, 45) else e.FireEvent(event) end
                lap(e, 2, 10, 2)
                e.state.now = e.state.now + 65
                for _, timer in ipairs(e.state.timers) do if timer.delay == 64 then timer.cb() end end
                local r = n.RouteValues.Rows("209")[2]
                eq(r.n, won and 3 or 4, event)
                if not won then
                    eq(r.samples[1].sec, 370)
                    eq(r.samples[1].copper, 70000)
                end
            end
        end
    end)

    test("Pruning a won roll inside the instance never turns it into a loss", function()
        for _, prune in ipairs({ false, true }) do
            local e, n = runs()
            local link = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
            e.GetLootRollItemLink = function() return link end
            reset(e)
            lap(e, 2, 360, 5, function()
                e.FireEvent("START_LOOT_ROLL", 45, 60000)
                e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
                e.state.now = e.state.now + 65
                if prune then n.Tracker.AwaitingLoot(n.db.session) end
            end)
            eq(n.RouteValues.Rows("209")[2].n, 3)
        end
    end)

    test("A quote survives New and a vendor receipt can settle the last missing price", function()
        for _, sale in ipairs({ false, true }) do
            local e, n = runs()
            local link = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
            local price
            e.state.items[12811] = { name = "Righteous Orb", link = link, quality = 1, sellPrice = 10000 }
            e.TSM_API = { GetCustomPriceValue = function(src) if src == "DBMinBuyout" then return price end end }
            reset(e)
            lap(e, 2, 360, 5, function() e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link)) end)
            eq(n.RouteValues.Rows("209")[2].n, 3)
            if sale then
                local key = n.Tracker.ItemKey(link, 12811)
                assert(n.Tracker.ConfirmSale({ entry = n.db.session.items[key], key = key, id = 12811, unitPrice = 10000,
                    stackCount = 1, origin = { run = n.db.runHistory[1].lootSerial, zone = "inst:209" } }))
                n.Tracker.RefreshSales()
                eq(n.RouteValues.Rows("209")[2].samples[1].copper, 60000)
            else
                price = 100000
                n.Prices.InvalidateCache()
                n.Emit("PRICES_UPDATED")
                n.Tracker.NewSession()
                n.Tracker.StartSession()
                lap(e, 2, 60, 2)
                eq(n.RouteValues.Rows("209")[2].samples[1].copper, 165000)
            end
            eq(n.RouteValues.Rows("209")[2].n, 4)
        end
    end)

    test("Changing zones before reset or going straight to town invalidates the door", function()
        for _, mode in ipairs({ "travel", "city", "resting" }) do
            local e, n = runs()
            e.state.now = e.state.now + 5
            if mode ~= "travel" then portal(e, true) end
            e.state.zoneName = mode == "city" and "Orgrimmar" or "Tanaris"
            e.state.resting = mode == "resting"
            portal(e, false)
            reset(e)
            e.state.resting, e.state.zoneName = false, "Tanaris"
            eq(n.Lockouts.Forecast(), nil, mode)
        end
    end)

    test("An entry refusal moves the transfer from active time to waiting on either side of the door", function()
        for _, before in ipairs({ true, false }) do
            local e, n = runs()
            e.state.now = e.state.now + 25
            portal(e, true)
            e.state.now = e.state.now + 6
            if before then e.FireEvent("CHAT_MSG_SYSTEM", e.ERR_TOO_MANY_INSTANCES) end
            portal(e, false)
            if not before then e.FireEvent("CHAT_MSG_SYSTEM", e.ERR_TOO_MANY_INSTANCES) end
            n.Tracker.NewSession()
            eq(n.db.sessionLog[1].elapsed, 3780)
            eq(n.db.sessionLog[1].effective, 7811)
        end
    end)

    test("Effective session rate includes online waits and excludes manual and AFK pauses and logout", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        lap(e, 2, 360, 9)
        e.state.now = e.state.now + 60
        t.PauseSession("afk")
        e.state.now = e.state.now + 120
        t.PauseSession("outside")
        e.state.now = e.state.now + 30
        t.OnLogout()
        e.state.now = e.state.now + 600
        t.OnLogin()
        e.state.now = e.state.now + 90
        t.PauseSession()
        e.state.now = e.state.now + 120
        t.ResetSession()
        local row = n.RunReview.SessionRows()[1]
        eq(row.elapsed, 360)
        eq(row.log.effective, 540)
        eq(row.gph, 900000)
        eq(row.effectiveGph, 600000)
        row.log.effective = nil
        eq(n.RunReview.SessionRow(row.log).effectiveGph, nil)
    end)

    test("Routes use the selected amounts per run and leave the underlying samples unchanged", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n = runs(locale)
            local samples = n.RouteValues.Rows("209")[2].samples
            samples[1].confirmed, samples[1].sec = 10000, 90
            samples[2].confirmed, samples[2].sec = 20000, 360
            samples[3].confirmed, samples[3].sec = 60000, 720
            local safe = n.RouteValues.Rows("209", true)[2]
            eq(safe.active, 300000, "median of the individual rates")
            eq(safe.cap, 100000)
            eq(safe.copper, 20000)
            eq(safe.star, "")
            local snapshots = 0
            local snapshot = n.Tracker.GetLifetimeStats
            n.Tracker.GetLifetimeStats = function(...)
                snapshots = snapshots + 1
                return snapshot(...)
            end
            n.Window.ShowRoutes({ key = "209", name = zf })
            local p
            for _, f in ipairs(e.state.frames) do if f.routes then p = f end end
            local panel = p.routes
            eq(#p.rows, 0)
            eq(#panel.rows, 2)
            eq(p.kpis[1]:IsVisible(), false)
            eq(panel.active.sub:GetText(), n.L.ROUTE_BOSSES:format(2))
            eq(panel.cap.sub:GetText(), n.L.ROUTE_BOSSES:format(6))
            eq(panel.list[2].star, "*")
            p.spotBasis:Click()
            eq(panel.active.sub:GetText(), n.L.ROUTE_BOSSES:format(6))
            eq(panel.list[2].active, safe.active)
            eq(panel.rows[2].fields.est:IsShown(), false)
            eq(panel.rows[2].fields.value:GetText(), n.FormatGold(20000, true))
            eq(panel.rows[2].fields.active:GetText(), n.FormatGPH(300000) .. n.L.GPH_UNIT_SHORT)
            local first = panel.list
            p:Refresh(true, e.state.now + 1)
            eq(panel.list, first)
            eq(snapshots, 0)
            panel.back:Click()
            eq(snapshots, 1)
            eq(p.kpis[1]:IsVisible(), true)
            eq(p.spotBasis.sw._syncOn, true)
            eq(#p.rows, 1)
            eq(n.RouteValues.Rows("209")[2].copper, 90000)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("The first priced boss run is visible without confirming a route or inventing a rate", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n = boot({ locale = locale })
            n.Tracker.StartSession()
            lap(e, 6, 880, 9)
            n.Window.ShowRoutes({ key = "209", name = zf })
            local p
            for _, f in ipairs(e.state.frames) do if f.routes then p = f end end
            local panel = p.routes
            eq(panel.runs:GetText(), n.L.STATS_RUN_ONE)
            eq(panel.list[1].n, 1)
            eq(panel.list[1].active, nil)
            eq(panel.cap:IsVisible(), false)
            eq(#n.RouteValues.Rows("209"), 0)
            eq(n.db.bestRuns["209"].runs[1].route, nil)
            local sample = panel.list[1].samples[1]
            eq(sample.route, nil)
            local row = panel.rows[1]
            eq(row.last.time:GetText(), n.FormatDurationShort(880))
            eq(row.before, nil)
            assert(p.spotBasis:IsVisible())
            sample.confirmed = 0
            n.Window.Refresh()
            eq(row.last.amount:GetText(), "9g 00s*")
            eq(row.last.est:GetText(), "9g 00s")
            p.spotBasis:Click()
            eq(row.last.amount:GetText(), "0g")
            eq(row.last.est:IsVisible(), false)
            eq(row.last.safe:IsVisible(), false)
            eq(panel.visits.amount:GetText(), n.L.STATS_CONFIRMED)
            row._scripts.OnEnter(row)
            assert(table.concat(e.GameTooltip.lines):find("0g", 1, true))
            p.spotBasis:Click()
            row._scripts.OnLeave(row)
            reset(e)
            lap(e, 6, 900, 12)
            n.Window.Refresh()
            eq(row.last.amount:GetText(), "12g 00s")
            assert(row.before:IsVisible())
            eq(row.before.amount:GetText(), "9g 00s*")
            eq(panel.list[1].active, nil)
            eq(panel.active:IsVisible(), false)
            reset(e)
            lap(e, 6, 890, 11)
            n.Window.Refresh()
            eq(panel.list[1].n, 3)
            assert(panel.active:IsVisible())
            eq(panel.visits:IsVisible(), false)
            eq(row.last:IsVisible(), false)
            eq(row.before:IsVisible(), false)
            eq(sample.confirmed, 0)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("The profile leaves an unfinished, unmatched or resumed first visit out of its priced runs", function()
        local e, n = boot({ locale = "deDE" })
        n.Tracker.StartSession()
        lap(e, 6, 880, 9)
        local function profile() return n.RouteValues.Rows("209", false, true) end
        local sample = profile()[1].samples[1]
        local sec, at = sample.sec, sample.at
        sample.sec = sec + 1
        eq(#profile(), 0)
        sample.sec, sample.at = sec, at - 1
        eq(#profile(), 0)
        sample.at = at
        eq(profile()[1].n, 1)
        portal(e, true)
        eq(#profile(), 0)
        e.state.now = e.state.now + 60
        portal(e, false)
        eq(profile()[1].n, 1)
        eq(profile()[1].samples[1].sec, 940)
        eq(#n.RouteValues.Rows("209"), 0)
        eq(n.RouteValues.Compare("209", 600), nil)
        eq(n.RunReview.MeasuredAmount({ copper = 0, confirmed = 0 }), "0g")
        eq(next(n.Diagnostics), nil)
    end)

    test("Route cards handle an empty instance, a single rate and a tie at the displayed precision", function()
        local e, n = boot()
        local rows = {}
        n.RouteValues.Rows = function() return rows end
        n.Window.ShowRoutes({ key = "209", name = zf })
        local panel
        for _, f in ipairs(e.state.frames) do if f.routes then panel = f.routes end end
        eq(panel.active:IsVisible(), false)
        eq(panel.cap:IsVisible(), false)
        eq(#panel.rows, 0)
        rows[1] = { n = 1, bosses = 2 }
        n.Window.Refresh()
        assert(panel.pending:IsVisible())
        eq(panel.rows[1].fields.active:IsVisible(), false)
        rows[2] = { n = 3, bosses = 4, sec = 800, copper = 123456, safe = 123456, est = 0,
            active = 555552, cap = 555552, star = "", samples = {} }
        n.Window.Refresh()
        eq(panel.active.lbl:GetText(), n.Upper(n.L.ROUTE_ACTIVE))
        eq(panel.pending:IsVisible(), false)
        rows[1] = { n = 4, bosses = 2, sec = 600, copper = 92600, safe = 80000, est = 12600,
            active = 555600, cap = 463000, star = "*", samples = {} }
        n.Window.Refresh()
        eq(panel.active.sub:GetText(), n.L.ROUTE_TIED)
        eq(panel.cap.sub:GetText(), n.L.ROUTE_BOSSES:format(4))
        eq(panel.active.val:GetText(), n.FormatGPH(555600) .. n.L.GPH_UNIT_SHORT .. "*")
        eq(next(n.Diagnostics), nil)
    end)

    test("Stats opens the route list by left click and preserves the spot after a cancelled removal", function()
        local e, n = runs()
        n.Window.Show("stats")
        for _, p in ipairs(e.state.frames) do
            if p.colHeads then
                local row = p.rows[1]
                row:Click("RightButton")
                row:Click("LeftButton")
                assert(p.routes:IsShown())
                eq(#p.routes.list, 2)
                assert(p.routes.zoneIco:IsShown())
                eq(p.routes.zoneIco:GetTexture(), row.zoneIco:GetTexture())
                eq(p.routes.vecIco:IsShown(), false)
                p.routes:Refresh("98765", "Unlisted")
                eq(p.routes.zoneIco:IsShown(), false)
                assert(p.routes.vecIco:IsShown())
                p.routes.back:Click()
                eq(p.routes:IsShown(), false)
                row:Click("RightButton")
                assert(n.db.lifetime.zones["inst:209"])
                return
            end
        end
        error("missing stats")
    end)
end
