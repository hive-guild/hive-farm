-- Finished sessions, time left to the gold goal and what a shared session says.
return function(test, eq, boot)
    local function find(e, key)
        for _, frame in ipairs(e.state.frames) do
            if frame[key] then return frame end
        end
    end

    local function zone(e, name, id)
        e.state.inInstance = id ~= nil
        e.state.instanceType = id and "party" or "none"
        e.state.instanceID, e.state.instanceName = id or 0, id and name or ""
        e.state.zoneName = name
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
    end

    -- A trip through Tanaris into Zul'Farrak, finished with New.
    local function farm(e, n, gold, minutes)
        zone(e, "Tanaris")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 60
        zone(e, "Zul'Farrak", 209)
        e.state.now = e.state.now + (minutes - 1) * 60
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. gold .. " Gold.")
        n.Tracker.ResetSession()
    end

    test("New keeps the finished session with its main spot, time and value", function()
        local e, n = boot({ locale = "deDE" })
        farm(e, n, 30, 30)
        local rows = n.RunReview.SessionRows()
        eq(#rows, 1)
        eq(rows[1].name, "Zul'Farrak", "the longest stay names the session, not the last or first zone")
        eq(rows[1].isInstance, true)
        eq(rows[1].elapsed, 1800)
        eq(rows[1].total, 300000)
        eq(rows[1].confirmed, 300000)
        eq(rows[1].gph, 600000)
        eq(rows[1].log.received, 300000)
        eq(#rows[1].log.spots, 2)
        eq(n.Tracker.GetStats().gross, 0, "the live session starts from zero")
        eq(n.Tracker.GetLifetimeStats().total, 300000, "the sum still counts it exactly once")
    end)

    test("An untouched or empty session leaves no entry and the list stays short", function()
        local e, n = boot({ locale = "deDE" })
        n.Tracker.ResetSession()
        n.Tracker.StartSession()
        e.state.now = e.state.now + 30
        n.Tracker.ResetSession()
        eq(#n.db.sessionLog, 0)
        for i = 1, 33 do farm(e, n, i, 5) end
        eq(#n.db.sessionLog, 30)
        eq(n.db.sessionLog[1].copper, 330000, "newest first")
        eq(n.db.sessionLog[30].copper, 40000)
    end)

    test("Session totals follow the cost settings and a broken entry is dropped on load", function()
        local e, n = boot({ locale = "deDE" })
        zone(e, "Winterquell")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 3600
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
        n.Tracker.AddRepairCost(40000)
        n.Tracker.ResetSession()
        n.db.prices.deductRepairs = true
        eq(n.RunReview.SessionRows()[1].total, 60000)
        eq(n.RunReview.SessionRows()[1].safeGph, 60000, "the safe part of the bar never outgrows the rate beside it")
        n.db.prices.deductRepairs = false
        eq(n.RunReview.SessionRows()[1].safeGph, 100000)
        eq(n.RunReview.SessionRows()[1].total, 100000)
        table.insert(n.db.sessionLog, 1, { at = "gestern" })
        table.insert(n.db.sessionLog, false)
        e.HIVEFarmDB = n.db
        n.InitDB()
        eq(#n.db.sessionLog, 1)
        eq(n.db.sessionLog[1].copper, 100000)
    end)

    test("A held history click stays with its session across list changes and hidden panels", function()
        local e, n = boot({ locale = "deDE" })
        for i = 1, 3 do farm(e, n, 10 * i, 20) end
        n.Window.Show("stats")
        local page = find(e, "colHeads")
        page.SetView("log")
        local row = page.rows[1]
        local shared
        n.Tracker.ShareSummary = function(_, _, rec) shared = rec end
        e.state.shiftDown = true
        row._scripts.OnMouseDown(row, "LeftButton")
        local old = row._zone.log
        n.RunReview.RemoveSession(old)
        assert(row._zone.log ~= old)
        row:Click("LeftButton")
        eq(shared, nil)
        row._scripts.OnMouseDown(row, "LeftButton")
        n.Window.Show("prices")
        row:Click("LeftButton")
        eq(shared, nil)
        n.Window.Show("stats")
        page.SetView("log")
        row._scripts.OnMouseDown(row, "LeftButton")
        n.Window.Refresh()
        row:Click("LeftButton")
        eq(shared, row._zone.log)

        e.state.shiftDown = false
        row.del._scripts.OnMouseDown(row.del, "LeftButton")
        page.SetView("all")
        page.SetView("log")
        row.del:Click()
        row.del:Click()
        eq(#n.db.sessionLog, 2, "only the second click may arm this session")
        row.del:Click()
        eq(#n.db.sessionLog, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("The Stats tab lists, shares, removes and clears sessions without touching spot totals", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local L = n.L
            for i = 1, 3 do
                zone(e, "Zul'Farrak", 209)
                n.Tracker.StartSession()
                e.state.now = e.state.now + 1200
                e.FireEvent("CHAT_MSG_MONEY", (locale == "deDE" and "Ihr plündert %d Gold." or "You loot %d Gold"):format(i * 10))
                n.Tracker.ResetSession()
            end
            local before = n.Tracker.GetLifetimeStats().total
            n.Window.Show("stats")
            local p = find(e, "colHeads")
            eq(#p.rows, 1, "one spot only needs one row")
            p.SetView("log")
            eq(p.sortSeg:IsShown(), false)
            eq(p.colHeads[4]:GetText(), L.GOLD_RECEIVED)
            eq(p.rows[3]:IsShown(), true)
            eq(p.rows[1].val:GetText(), n.FormatGold(300000, true))
            assert(p.rows[1].when:GetText():find(L.DAY_TODAY, 1, true))
            assert(p.footnote:GetText():find("90g", 1, true), "best rate: " .. tostring(p.footnote:GetText()))

            local row = p.rows[1]
            eq(row.del:GetAlpha(), 0, "crosses stay out of the way")
            row._scripts.OnEnter(row)
            eq(row.del:GetAlpha(), 1)
            assert(table.concat(e.GameTooltip.lines, "\n"):find(L.SESSIONS_SHARE, 1, true))
            local shared
            n.Tracker.ShareSummary = function(_, kind, rec) shared = n.Tracker.FormatShareText(kind, nil, rec) end
            row:Click("LeftButton")
            eq(shared, nil, "a plain click does nothing")
            e.state.shiftDown = true
            row:Click("LeftButton")
            e.state.shiftDown = false
            assert(shared:find("90g/h", 1, true) and shared:find("Zul'Farrak", 1, true), shared)

            row:Click("RightButton")
            eq(#n.db.sessionLog, 3, "the first right-click only asks")
            row._scripts.OnLeave(row)
            eq(row.del:GetAlpha(), 1, "the open question stays visible")
            row:Click("RightButton")
            eq(#n.db.sessionLog, 2)
            p.clearBtn:Click()
            eq(p.clearBtn.label:GetText(), L.SESSIONS_RESET_CONFIRM)
            eq(#n.db.sessionLog, 2)
            p.SetView("all")
            p.clearBtn:Click()
            eq(p.clearBtn.label:GetText(), L.STATS_RESET_CONFIRM)
            assert(n.Tracker.GetLifetimeStats().total == before, "switching lists cancels the open question")
            p.SetView("log")
            p.clearBtn:Click()
            p.clearBtn:Click()
            eq(#n.db.sessionLog, 0)
            eq(p.empty:GetText(), L.SESSIONS_EMPTY)
            eq(n.Tracker.GetLifetimeStats().total, before)
            p.SetView("all")
            eq(p.sortSeg:IsShown(), true)
            eq(p.rows[1].when:IsShown(), false)
        end
    end)

    test("The goal shows the time left in the tile and the window and follows the clock", function()
        local e, n = boot({ locale = "enUS" })
        eq(n.FormatMinutes(48), "48m")
        eq(n.FormatMinutes(65), "1h 05m")
        n.HUD.SetShown(true)
        n.HUD.SetMode("compact")
        n.SetGoldGoal(100)
        eq(n.GoalMinutes(0, 0), nil)
        zone(e, "Winterspring")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 1800
        e.FireEvent("CHAT_MSG_MONEY", "You loot 25 Gold")
        n.HUD.Refresh()
        n.Window.Show("session")
        local tile, page = find(e, "goalPct"), find(e, "goalEta")
        eq(tile.goalPct:GetText(), "25% · ~1h 30m")
        eq(page.goalEta:GetText(), "~1h 30m")
        e.state.now = e.state.now + 600
        n.HUD.Refresh(true, e.state.now)
        n.Window.Refresh(true, e.state.now)
        eq(tile.goalPct:GetText(), "25% · ~2h 00m", "a slower hour needs longer")
        eq(page.goalEta:GetText(), "~2h 00m")
        e.FireEvent("CHAT_MSG_MONEY", "You loot 80 Gold")
        n.HUD.Refresh()
        n.Window.Refresh()
        eq(tile.goalPct:GetText(), "100%")
        eq(page.goalEta:GetText(), "")
    end)

    test("A one-gold target stays below 100 percent until the last copper", function()
        local e, n = boot({ locale = "enUS" })
        n.HUD.SetShown(true)
        n.SetGoldGoal(1)
        zone(e, "Winterspring")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 120
        e.FireEvent("CHAT_MSG_MONEY", "You loot 99 Silver, 99 Copper")
        n.HUD.Refresh()
        n.Window.Show("session")
        local tile, page = find(e, "goalPct"), find(e, "goalEta")
        eq(n.Tracker.GetStats().gross, 9999)
        eq(page.kpis[1].sub:GetText(), "Goal 1g · 99%")
        eq(tile.goalPct:GetText(), "99% · ~1m")
        eq(tile.goalFill:GetWidth(), 261)
        eq(page.goalFill._color[2], n.UI.COLOR.gold[2])
        eq(n.db.session.goalAlerted, false)
        n.HUD.SetMode("micro")
        local bar = find(e, "gphHit")
        assert(bar.goalFill:GetWidth() < bar.goalTrack:GetWidth())
        e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Copper")
        n.HUD.Refresh()
        n.Window.Refresh()
        eq(bar.goalFill:GetWidth(), bar.goalTrack:GetWidth())
        eq(page.kpis[1].sub:GetText(), "Goal 1g · 100%")
        eq(page.goalFill._color[2], n.UI.COLOR.ok[2])
        eq(n.db.session.goalAlerted, true)
        n.HUD.SetMode("compact")
        eq(tile.goalPct:GetText(), "100%")
        eq(tile.goalFill:GetWidth(), 262)
        eq(next(n.Diagnostics), nil)
    end)

    test("Sharing a running session names the spot", function()
        local e, n = boot({ locale = "enUS" })
        zone(e, "Winterspring")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 1800
        e.FireEvent("CHAT_MSG_MONEY", "You loot 25 Gold")
        assert(n.Tracker.FormatShareText("session"):find("· Winterspring ·", 1, true), n.Tracker.FormatShareText("session"))
    end)

    test("History compares priced sessions on one scale and never reuses a bar on the spot list", function()
        local e, n = boot({ locale = "deDE" })
        farm(e, n, 30, 30)
        n.db.sessionLog = {
            { at = e.state.now, elapsed = 600, effective = 1200, copper = 60000, confirmed = 60000 },
            { at = e.state.now - 2000, elapsed = 600, pending = 1, copper = 900000, confirmed = 0 },
            { at = e.state.now - 3000, elapsed = 600, copper = 30000, confirmed = 30000 },
        }
        n.Window.Show("stats")
        local p = find(e, "colHeads")
        p.SetView("log")
        eq(p.rows[1].gph.rate:GetWidth(), 68)
        eq(p.rows[1].effective.rate:GetWidth(), 34)
        eq(p.rows[2].gph.rate, nil)
        eq(p.rows[3].gph.rate:GetWidth(), 34)
        eq(p.rows[3].effective.rate, nil)
        p.SetView("all")
        eq(p.rows[1].gph.rate:IsShown(), false)
        eq(p.rows[1].effective.track:IsShown(), false)
        local controls = p.sortSeg.buttons
        controls[2]:Click()
        p.spotBasis:Click()
        eq(p.colHeads[5]:GetText(), n.L.STATS_COL_RATE)
        eq(p.spotBasis.sw._syncOn, true)
        p.spotBasis:Click()
        eq(p.colHeads[5]:GetText(), n.L.STATS_COL_RATE)
        eq(controls[2].arrow._vertexColor[2], n.UI.COLOR.gold[2])
    end)

    test("Damaged details in a saved session never break the list or its tooltip", function()
        local e, n = boot({ locale = "enUS" })
        farm(e, n, 0, 30)
        local bad = "x"
        for _, patch in ipairs({ { spots = { 1 } }, { spots = bad }, { repair = bad, consumables = bad }, { runs = bad },
            { pending = bad }, { received = bad }, { char = 5 }, { spots = { { key = "inst:209" } } } }) do
            local rec = { at = e.state.now, elapsed = 1800, copper = 250000, confirmed = 250000 }
            for key, value in pairs(patch) do rec[key] = value end
            table.insert(n.db.sessionLog, 1, rec)
        end
        e.HIVEFarmDB = n.db
        n.InitDB()
        n.db.prices.deductRepairs, n.db.prices.deductConsumables = true, true
        n.Window.Show("stats")
        local p = find(e, "colHeads")
        p.SetView("log")
        for _, row in ipairs(p.rows) do
            eq(row:IsShown(), true)
            row._scripts.OnEnter(row)
        end
        eq(#n.RunReview.SessionRows(), 9)
        eq(n.RunReview.SessionRows()[1].total, 250000)
    end)

    test("A paused window does no goal arithmetic", function()
        local e, n = boot({ locale = "enUS" })
        n.SetGoldGoal(100)
        zone(e, "Winterspring")
        n.Tracker.StartSession()
        e.state.now = e.state.now + 1800
        e.FireEvent("CHAT_MSG_MONEY", "You loot 25 Gold")
        n.Window.Show("session")
        n.Tracker.PauseSession()
        n.Window.Refresh()
        local calls, original = 0, n.GoalMinutes
        n.GoalMinutes = function(...) calls = calls + 1; return original(...) end
        for _ = 1, 60 do
            e.state.now = e.state.now + 1
            n.Window.Refresh(true, e.state.now)
        end
        eq(calls, 0)
    end)
    test("Reopening stats reuses only the live loot subtotals and keeps time and prices current", function()
        local e, n = boot({ locale = "enUS" })
        local t, state = n.Tracker, n.TrackerState
        local link = "|cffffffff|Hitem:4338::::::::60:::::::|h[Mageweave Cloth]|h|r"
        e.state.items[4338] = { id = 4338, name = "Mageweave Cloth", link = link, quality = 1,
            icon = 132892, bindType = 0, classID = 7, sellPrice = 100 }
        zone(e, "Tanaris")
        t.StartSession()
        t.AddLootedItem(link, 4338, 3)
        local entry = t.GetSortedItems()[1]
        t.SetItemRule(entry.key, 4338, "custom", 11111, false, link)
        e.state.now = e.state.now + 180
        local calls, split = 0, state.splitValue
        state.splitValue = function(...) calls = calls + 1; return split(...) end
        n.Window.Show("stats")
        assert(calls > 0)
        calls = 0
        for _ = 1, 10 do
            n.Window.Show("session")
            e.state.now = e.state.now + 1
            n.Window.Show("stats")
        end
        eq(calls, 0)
        local function check()
            local view = t.GetLifetimeStats(e.state.now, false, "gph", true)
            local full = t.GetLifetimeStats(e.state.now, false, "gph")
            for _, key in ipairs({ "elapsed", "gross", "confirmed", "ahEstCopper", "pendingCount", "avgGph", "total" }) do
                eq(view[key], full[key], key)
            end
            eq(#view.zones, #full.zones)
            for i, spot in ipairs(view.zones) do
                for _, key in ipairs({ "key", "elapsed", "gph", "safeGph", "confirmed", "ahEstCopper", "total" }) do
                    eq(spot[key], full.zones[i][key], key)
                end
            end
            return view
        end
        local first = check()
        eq(first.elapsed, 190)
        eq(first.total, 33333)
        first.zones[1].ahEstCopper = 0
        eq(check().zones[1].ahEstCopper, 33333, "rendered rows never alias the stored amounts")
        zone(e, "Winterspring")
        t.AddLootedItem(link, 4338, 2)
        eq(check().total, 55555)
        local sold = t.ConfirmSale({ entry = entry, id = 4338, key = entry.key, stackCount = 1,
            origin = { zone = "world:Tanaris" }, unitPrice = 100 })
        assert(sold)
        t.RefreshSales()
        eq(check().total, 44544)
        t.SetItemRule(entry.key, 4338, "custom", 20000, false, link)
        eq(check().total, 80100)
        t.AddLootedItem("|Hitem:12345|h[Cloth]|h", 12345, 1)
        eq(check().pendingCount, 1)
        e.state.items[12345] = { name = "Cloth", quality = 1, sellPrice = 122 }
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 12345, true)
        eq(check().total, 80222)
        eq(t.RemoveLifetimeZone("world:Tanaris"), true)
        eq(check().total, 40122)
        t.ResetLifetime()
        eq(check().total, 0)
        t.AddLootedItem(link, 4338, 1)
        eq(check().total, 20000)
        t.ResetSession()
        eq(state.perf.spotLoot, nil)
        eq(check().total, 20000)
        eq(next(n.Diagnostics), nil)
    end)

    test("Removing a spot before or after New keeps the other spot's time and share of costs", function()
        for _, archive in ipairs({ false, true }) do
            for _, pending in ipairs({ false, true }) do
                local e, n = boot()
                local t = n.Tracker
                n.db.prices.deductRepairs = true
                zone(e, "Tanaris")
                t.StartSession()
                for _, name in ipairs({ "Tanaris", "Winterspring" }) do
                    zone(e, name)
                    if pending and name == "Winterspring" then
                        t.AddLootedItem("|Hitem:12345|h[Cloth]|h", 12345, 1)
                    else
                        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Silber, 22 Kupfer.")
                    end
                    e.state.now = e.state.now + 600
                end
                t.AddRepairCost(100)
                t.PauseSession()
                if archive then t.ResetSession() end
                eq(t.RemoveLifetimeZone("world:Tanaris"), true)
                eq(t.GetLifetimeStats().elapsed, 600)
                if not archive then t.ResetSession() end
                e.state.items[12345] = { name = "Cloth", quality = 1, sellPrice = 122 }
                e.FireEvent("ITEM_DATA_LOAD_RESULT", 12345, true)
                local st = t.GetLifetimeStats()
                eq(st.elapsed, 600)
                eq(st.zones[1].elapsed, 600)
                eq(st.repairCopper, 50)
                eq(st.avgGph, 432)
                eq(t.RemoveLifetimeZone("world:Tanaris"), false)
            end
        end
    end)

    test("First minute shares only the amount and time, including in the session log", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local t = n.Tracker
            t.StartSession()
            e.FireEvent("CHAT_MSG_MONEY", locale == "deDE" and "Ihr plündert 10 Gold." or "You loot 10 Gold.")
            e.state.now = e.state.now + 5
            local text = t.FormatShareText("session")
            assert(text:find("10g", 1, true) and text:find("0:05", 1, true), text)
            assert(not text:find("/h", 1, true), text)
            eq(t.GetStats().netGph, 0)
            eq(t.GetStats(e.state.now + 55).netGph, 6000000)
            t.ResetSession()
            assert(not t.FormatShareText("log", nil, n.db.sessionLog[1]):find("/h", 1, true))
        end
    end)

end
