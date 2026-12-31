return function(test, eq, boot)
    local link = "|cff9d9d9d|Hitem:9001::::::::60:::::::|h[Broken Fang]|h|r"
    local function price(e, copper)
        e.state.items[9001] = { id = 9001, name = "Broken Fang", link = link, quality = 0, sellPrice = copper }
    end
    local function zone(e, id)
        e.state.inInstance = id ~= nil
        e.state.instanceType = id and "party" or "none"
        e.state.instanceID = id or 0
        e.state.instanceName = id == 349 and "Maraudon" or id and "Zul'Farrak" or ""
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
    end
    local function reset(e, seconds)
        e.FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak has been reset.")
        e.state.now = e.state.now + (seconds or 1)
    end
    local function money(e, gold)
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. gold .. " Gold.")
    end
    local function drop(e, qty)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, qty or 1))
    end
    local function leave(e, seconds)
        e.state.now = e.state.now + seconds
        zone(e)
    end
    local function bind(e, guild, restart)
        local updates = {}
        local stop, initial = e.HIVEFarmAPI.v1.SubscribeZF(guild or "guild", function(s)
            updates[#updates + 1] = s
        end, restart)
        return updates, stop, initial
    end
    local function ready()
        local e, n = boot({ playerGUID = "Player-1-A", locale = "deDE" })
        n.Tracker.StartSession()
        local updates, stop, initial = bind(e)
        return e, n, updates, stop, initial
    end

    test("Mine first sync keeps 27 verified visits after the shared history rolls over", function()
        local e, n = boot({ playerGUID = "Player-1-A", locale = "deDE" })
        n.Tracker.StartSession()
        for i = 1, 27 do
            if i > 1 then reset(e, 60) end
            zone(e, 209)
            money(e, i <= 9 and 19 or 18)
            leave(e, 900)
        end
        eq(#n.db.runHistory, 20)
        local _, stop, first = bind(e, "guild", true)
        eq(first.runs, 27)
        eq(first.copper, 4950000)
        eq(first.seconds, 24300)
        eq(first.bestCopper, nil)
        stop(true)
        reset(e)
        zone(e, 209)
        money(e, 32)
        leave(e, 300)
        local _, _, again = bind(e, "guild", true)
        eq(again.runs, 27)
        eq(again.copper, first.copper)
        local _, _, other = bind(e, "other", true)
        eq(other.runs, 0)
    end)

    test("Mine can bind inside the first door before the pull and read back a missed update", function()
        local e, n = boot({ playerGUID = "Player-1-A", locale = "deDE" })
        n.Tracker.StartSession()
        zone(e, 209)
        e.state.now = e.state.now + 5
        local stop, initial, read = e.HIVEFarmAPI.v1.SubscribeZF("guild", function() error("offline") end, true)
        eq(initial.runs, 0)
        money(e, 15)
        leave(e, 715)
        local latest = read()
        eq(latest.runs, 1)
        eq(latest.copper, 150000)
        eq(latest.seconds, 720)
        latest.copper = 0
        eq(read().copper, 150000)
        local _, _, replaced = e.HIVEFarmAPI.v1.SubscribeZF("guild", function() end)
        eq(read(), nil)
        stop(true)
        eq(replaced().runs, 1)
        local cancel, _, current = e.HIVEFarmAPI.v1.SubscribeZF("guild", function() end)
        cancel(true)
        eq(current(), nil)
    end)

    test("the ZF spot tooltip separates the character's shared runs from account totals", function()
        for _, locale in ipairs({ "enUS", "deDE", "koKR" }) do
            local e, n = boot({ playerGUID = "Player-1-A", locale = locale })
            n.Tracker.StartSession()
            local stop = e.HIVEFarmAPI.v1.SubscribeZF("guild", function() end, false,
                { runs = 12, copper = 1829828, seconds = 11094, bestCopper = 130454, bestEnd = n.Now() })
            n.db.lifetime.zones = { ["inst:209"] = { isInstance = true, name = "Zul'Farrak", runs = 27,
                elapsed = 25826, rawCopper = 4950000 } }
            n.Window.Show("stats")
            local row
            for _, f in ipairs(e.state.frames) do if f.sortSeg and f.rows then row = f.rows[1] end end
            row:ShowDetails()
            local tip = table.concat(e.GameTooltip.lines, " ")
            assert(tip:find("Die Mine", 1, true) and tip:find(n.L.STATS_RUNS_FMT:format(12), 1, true), tip)
            assert(tip:find("182g 98s", 1, true) and tip:find("59g 37s" .. n.L.GPH_UNIT_SHORT, 1, true), tip)
            stop(true)
            row:ShowDetails()
            assert(not table.concat(e.GameTooltip.lines, " "):find("Die Mine", 1, true))
        end
    end)

    test("Mine is optional, waits for the next visit, and isolates the subscription and snapshot", function()
        local e, n = boot({ playerGUID = "Player-1-A", locale = "deDE" })
        n.Tracker.StartSession()
        zone(e, 209)
        money(e, 4)
        eq(n.db.mine, nil)
        local updates, stop, initial = bind(e)
        eq(initial.runs, 0)
        eq(initial.v, 1)
        eq(initial.zone, 209)
        initial.copper = 55
        leave(e, 120)
        eq(#updates, 0)
        reset(e)
        local calls = 0
        local _, before = e.HIVEFarmAPI.v1.SubscribeZF("guild", function(s)
            calls = calls + 1
            s.copper = 99
            error("receiver")
        end)
        eq(before.copper, 0)
        stop(true)
        zone(e, 209)
        money(e, 1)
        eq(calls, 0)
        leave(e, 60)
        eq(calls, 1)
        local _, _, current = bind(e)
        eq(current.copper, 10000)
        eq(current.rev, 1)
        eq(n.db.runHistory[1].duration, 60)
    end)

    test("Mine ignores personal prices, filters, conversions, bag contents and non-farm transactions", function()
        for _, custom in ipairs({ true, false }) do
            local e, n, updates = ready()
            price(e, 523)
            if custom then
                n.db.prices.minQuality = 3
                e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 99999 end } } }
                n.Prices.OnAddonLoaded("Auctionator")
                n.Tracker.SetItemRule("item:9001", 9001, "custom", 2222, false, link)
            end
            zone(e, 209)
            money(e, 2)
            drop(e, 3)
            e.FireEvent("CHAT_MSG_LOOT", "Other receives loot: " .. link)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(link))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(link))
            e.FireEvent("LOOT_OPENED", true, true)
            drop(e)
            money(e, 5)
            e.FireEvent("LOOT_CLOSED")
            local dust = "|cffffffff|Hitem:11176::::::::60:::::::|h[Dream Dust]|h|r"
            e.state.items[11176] = { id = 11176, name = "Dream Dust", link = dust, quality = 1, sellPrice = 800 }
            e.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 13262)
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 13262)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(dust))
            for _, context in ipairs({ "TRADE_SHOW", "MAIL_SHOW", "MERCHANT_SHOW", "BANKFRAME_OPENED", "AUCTION_HOUSE_SHOW" }) do
                e.FireEvent(context)
                drop(e)
                money(e, 1)
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(link))
            end
            eq(#updates, 0)
            leave(e, 300)
            eq(#updates, 1)
            eq(updates[1].copper, 21569)
            eq(updates[1].pending, nil)
            eq(updates[1].seconds, 300)
            eq(updates[1].bestCopper, nil)
        end
    end)

    test("Mine counts measured active ZF visits only, rejecting idle doors, other maps, pauses and incomplete runs", function()
        local e, n, updates = ready()
        zone(e, 349)
        money(e, 3)
        leave(e, 200)
        zone(e, 209)
        leave(e, 80)
        reset(e)
        n.Tracker.PauseSession()
        zone(e, 209)
        money(e, 2)
        n.Tracker.StartSession()
        leave(e, 70)
        reset(e)
        zone(e, 209)
        money(e, 1)
        leave(e, 20)
        eq(#updates, 0)
        zone(e, 209)
        money(e, 2)
        leave(e, 40)
        eq(updates[1].seconds, 60)
        eq(updates[1].copper, 30000)
        reset(e)
        zone(e, 209)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        leave(e, 120)
        eq(updates[2].runs, 2)
        eq(updates[2].copper, 30000)
    end)

    test("Mine holds unresolved maps, preserves a visit across New, death and re-entry and ignores duplicate exits", function()
        local e, n, updates = ready()
        price(e, 888)
        zone(e, 0)
        money(e, 1)
        drop(e)
        e.state.now = e.state.now + 15
        zone(e, 209)
        e.state.deadOrGhost = true
        leave(e, 45)
        eq(#updates, 0)
        e.state.deadOrGhost = false
        e.state.now = e.state.now + 12
        zone(e, 209)
        n.Tracker.NewSession()
        money(e, 2)
        leave(e, 60)
        eq(#updates, 1)
        eq(updates[1].copper, 30888)
        eq(updates[1].seconds, 120)
        n.Tracker.ToggleRunSkipped(n.db.runHistory[1])
        n.Tracker.RemoveLifetimeZone("inst:209")
        n.Emit("RUN_FINISHED", n.db.runHistory[1])
        eq(#updates, 1)
        zone(e, 209)
        n.Emit("RUN_FINISHED", n.db.runHistory[1])
        money(e, 1)
        leave(e, 60)
        eq(updates[2].runs, 1)
        eq(updates[2].seconds, 180)
        eq(updates[2].copper, 40888)
        zone(e, 209)
        leave(e, 4)
        e.FireEvent("UI_ERROR_MESSAGE", 1, "Ihr habt in letzter Zeit zu viele Instanzen betreten.")
        for _, timer in ipairs(e.state.timers) do if timer.delay == 11 then timer.cb() end end
        eq(#updates, 2)
    end)

    test("Mine corrects one original second once after delayed metadata, distinguishing a genuine zero", function()
        local e, _, updates = ready()
        local start = e.state.now
        zone(e, 209)
        price(e, nil)
        drop(e, 3)
        e.state.now = start + 3599
        money(e, 3)
        e.state.now = start + 3600
        money(e, 10)
        leave(e, 0)
        eq(updates[1].copper, 130000)
        eq(updates[1].bestCopper, nil)
        eq(updates[1].pending, 1)
        price(e, 123)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, false)
        eq(#updates, 1)
        e.FireEvent("GET_ITEM_INFO_RECEIVED", 9001, true)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true)
        eq(#updates, 2)
        eq(updates[2].copper, 130369)
        eq(updates[2].bestCopper, 30369)
        eq(updates[2].bestEnd, start + 3600)
        eq(updates[2].pending, nil)
        reset(e)
        zone(e, 209)
        price(e, 0)
        drop(e)
        leave(e, 120)
        eq(updates[3].bestCopper, 130000)
        eq(updates[3].bestEnd, start + 3601)
        eq(updates[3].pending, nil)
    end)

    test("Mine puts a later group win in the original visit at the roll second", function()
        local e, _, updates = ready()
        zone(e, 209)
        local start = e.state.now
        price(e, 4000)
        money(e, 2)
        e.state.now = start + 3599
        e.GetLootRollItemLink = function() return link end
        e.FireEvent("START_LOOT_ROLL", 45, 60000)
        leave(e, 1)
        eq(updates[1].bestCopper, nil)
        e.HIVEFarmAPI.v1.SubscribeZF("guild", function(s) updates[#updates + 1] = s end)
        reset(e)
        zone(e, 209)
        money(e, 5)
        e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
        drop(e)
        eq(updates[2].runs, 1)
        eq(updates[2].copper, 24000)
        eq(updates[2].bestCopper, 24000)
        eq(updates[2].bestEnd, start + 3600)
        leave(e, 120)
        eq(updates[3].runs, 2)
        eq(updates[3].copper, 74000)
        eq(updates[3].bestCopper, 54000)
    end)

    test("Mine uses a real hour across resets, breaks, and a quiet pause", function()
        local e, n, updates = ready()
        local start = e.state.now
        zone(e, 209)
        money(e, 3)
        e.state.now = start + 600
        n.Tracker.PauseSession()
        e.state.now = start + 900
        n.Tracker.StartSession()
        leave(e, 900)
        reset(e, 900)
        zone(e, 209)
        money(e, 4)
        leave(e, 900)
        eq(updates[2].bestCopper, 70000)
        eq(updates[2].seconds, 2400)
        eq(updates[2].bestEnd, start + 3600)
        -- A break longer than 15 minutes still slides across the real 60-minute window.
        reset(e, 901)
        zone(e, 209)
        money(e, 10)
        leave(e, 3599)
        eq(updates[3].bestCopper, 140000)
    end)

    test("Mine partitions by character and guild and cuts the hour on revocation or a fresh opt-in", function()
        local e, n, updates, stop = ready()
        zone(e, 209)
        money(e, 2)
        leave(e, 1800)
        reset(e)
        zone(e, 209)
        money(e, 6)
        stop(true)
        local again, _, initial = bind(e)
        eq(initial.copper, 20000)
        leave(e, 600)
        eq(#again, 0)
        eq(#updates, 1)
        reset(e)
        zone(e, 209)
        money(e, 7)
        leave(e, 2000)
        eq(again[1].bestCopper, nil)
        local _, _, empty = bind(e, "other")
        eq(empty.runs, 0)
        reset(e)
        zone(e, 209)
        money(e, 3)
        local back, _, before = bind(e, "guild", true)
        leave(e, 800)
        eq(#back, 0)
        eq(before.runs, 2)
        local bank = boot({ playerGUID = "Player-1-B", savedDB = n.db, charName = "Bank" })
        local _, _, alt = bind(bank)
        eq(alt.runs, 0)
    end)

    test("Mine recovers an opted-in run through reload, alt login and late binding during world initialization", function()
        local e, n = ready()
        zone(e, 209)
        money(e, 4)
        e.state.now = e.state.now + 1200
        e.FireEvent("PLAYER_LOGOUT")
        local bank = boot({ playerGUID = "Player-1-B", savedDB = n.db, charName = "Bank", now = e.state.now + 20 })
        bank.FireEvent("PLAYER_LOGOUT")
        local main = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, locale = "deDE", now = e.state.now + 60 })
        zone(main, 209)
        main.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        local updates = bind(main)
        money(main, 2)
        leave(main, 2340)
        eq(updates[1].runs, 1)
        eq(updates[1].seconds, 3540)
        eq(updates[1].bestCopper, 60000)
        reset(main, 20)
        main.FireEvent("PLAYER_LOGOUT")
        local reloaded = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, locale = "deDE", now = main.state.now + 5 })
        zone(reloaded, 209)
        reloaded.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        local more = bind(reloaded)
        money(reloaded, 1)
        leave(reloaded, 120)
        eq(more[1].runs, 2)
        eq(more[1].copper, 70000)
    end)

    test("Mine suspends on missing consent, unobserved activity or an unknown clock", function()
        local e, n, updates, stop = ready()
        zone(e, 209)
        money(e, 1)
        stop()
        e.FireEvent("PLAYER_REGEN_DISABLED")
        local after, cancel = bind(e)
        leave(e, 200)
        eq(#updates, 0)
        eq(#after, 0)
        reset(e)
        cancel(true)
        zone(e, 0)
        money(e, 1)
        local current = bind(e, "guild", true)
        zone(e, 209)
        money(e, 1)
        leave(e, 200)
        eq(#current, 0)
        reset(e)
        zone(e, 209)
        local old = n.Now
        n.Now = function() return 0 end
        money(e, 2)
        n.Now = old
        leave(e, 200)
        eq(#current, 0)
    end)

    test("Mine only rechecks matching item variants and never invents a best hour from a stale overlap", function()
        local e, n, updates = ready()
        local second = link:gsub("9001::::::::", "9001::::::6::")
        local get = e.C_Item.GetItemInfo
        local known
        price(e, 1500)
        e.C_Item.GetItemInfo = function(query)
            if query == second and not known then return end
            return get(query)
        end
        zone(e, 209)
        drop(e)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(second))
        leave(e, 3600)
        eq(updates[1].copper, 1500)
        eq(updates[1].pending, 1)
        eq(updates[1].bestCopper, nil)
        reset(e, 3601)
        zone(e, 209)
        money(e, 5)
        leave(e, 120)
        known = true
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true)
        eq(updates[3].copper, 53000)
        eq(updates[3].bestCopper, nil)
        eq(updates[3].pending, nil)
        eq(next(n.Diagnostics), nil)
    end)

    test("Mine restores missing local totals once and never imports old runs during a login rebind", function()
        local e, n = boot({ playerGUID = "Player-1-A", locale = "deDE" })
        n.db.runHistory[1] = { instanceID = 209, owner = n.CharKey(), measured = true, visit = 123,
            duration = 600, at = n.Now() - 10, copper = 30000, confirmed = 10000 }
        local subscribe, calls = e.HIVEFarmAPI.v1.SubscribeZF, 0
        local function changed() calls = calls + 1 end
        local _, rebinding = subscribe("empty", changed)
        eq(rebinding.runs, 0)
        local backup = { copper = 100000, runs = 4, seconds = 2700, bestCopper = 60000, bestEnd = n.Now() - 200 }
        local _, restored = subscribe("original", changed, true, backup)
        eq(restored.copper, 100000)
        eq(restored.runs, 4)
        eq(restored.seconds, 2700)
        eq(restored.bestCopper, 60000)
        eq(restored.bestEnd, backup.bestEnd)
        backup.copper = 200000
        local _, existing = subscribe("original", changed, false, backup)
        eq(existing.copper, 100000)
        local _, old = subscribe("empty", changed, false, backup)
        eq(old.runs, 0)
        eq(calls, 0)
        for field, value in pairs({ runs = -1, seconds = 0 / 0, copper = 2.5, bestCopper = 200001, bestEnd = n.Now() + 1 }) do
            local bad = n.CopyValue(backup)
            bad[field] = value
            local _, ignored = subscribe(field, changed, true, bad)
            eq(ignored.runs, 0, field)
        end
        local updates = bind(e, "original")
        n.Tracker.StartSession()
        zone(e, 209)
        money(e, 1)
        leave(e, 600)
        eq(updates[1].copper, 110000)
        eq(updates[1].runs, 5)
        eq(updates[1].seconds, 3300)
        eq(updates[1].bestCopper, 60000)
    end)

    test("Mine retracts an entire visit and its record if the return leg missed activity", function()
        for _, earlier in ipairs({ false, true }) do
            local e, n, updates = ready()
            local first = e.state.now
            if earlier then
                zone(e, 209)
                money(e, 5)
                leave(e, 3600)
                reset(e)
            end
            zone(e, 209)
            money(e, 20)
            leave(e, 3600)
            eq(updates[#updates].bestCopper, 200000)
            e.state.now = e.state.now + 10
            zone(e, 209)
            n.Tracker.PauseSession()
            money(e, 1)
            n.Tracker.StartSession()
            leave(e, 300)
            local corrected = updates[#updates]
            eq(n.db.runHistory[1].measured, false)
            eq(n.db.runHistory[1].missedActivity, true)
            eq(corrected.runs, earlier and 1 or 0)
            eq(corrected.seconds, earlier and 3600 or 0)
            eq(corrected.copper, earlier and 50000 or 0)
            eq(corrected.bestCopper, earlier and 50000 or nil)
            eq(corrected.bestEnd, earlier and first + 3600 or nil)
            eq(corrected.rev, earlier and 3 or 2)
        end
    end)

    test("Mine rolls back delayed prices only for the withdrawn visit", function()
        for _, when in ipairs({ "before", "after" }) do
            local e, n, updates = ready()
            zone(e, 209)
            drop(e)
            leave(e, 3600)
            reset(e)
            zone(e, 209)
            drop(e, 3)
            leave(e, 90)
            eq(updates[2].pending, 2)
            price(e, 1500)
            if when == "before" then e.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true) end
            zone(e, 209)
            n.Tracker.PauseSession()
            money(e, 3)
            n.Tracker.StartSession()
            leave(e, 90)
            e.FireEvent("GET_ITEM_INFO_RECEIVED", 9001, true)
            local corrected = updates[#updates]
            eq(corrected.runs, 1)
            eq(corrected.seconds, 3600)
            eq(corrected.copper, 1500)
            eq(corrected.pending, nil)
            eq(corrected.bestCopper, 1500)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Mine keeps active seconds across an overnight logout without combining separate days into one hour", function()
        for _, before in ipairs({ 150, 3600 }) do
            local e, n = ready()
            local start = e.state.now
            zone(e, 209)
            money(e, 20)
            e.state.now = e.state.now + before
            e.FireEvent("PLAYER_LOGOUT")
            local main = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, now = e.state.now + 86400 })
            zone(main, 209)
            main.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            local updates = bind(main)
            money(main, 10)
            leave(main, 150)
            eq(updates[1].seconds, before + 150)
            eq(updates[1].runs, 1)
            eq(updates[1].copper, 300000)
            eq(updates[1].bestCopper, 200000)
            eq(updates[1].bestEnd, start + 3600)
        end
    end)

    test("Mine keeps an outstanding roll through New without crediting the new session", function()
        for _, result in ipairs({ "won", "expired", "cancelled" }) do
            local e, n, updates = ready()
            zone(e, 209)
            price(e, 4000)
            money(e, 2)
            e.state.now = e.state.now + 3599
            e.GetLootRollItemLink = function() return link end
            e.FireEvent("START_LOOT_ROLL", 45, 60000)
            leave(e, 1)
            eq(updates[1].bestCopper, nil)
            eq(updates[1].pending, 1)
            n.Tracker.NewSession()
            n.db.hud.dropAlert = false
            if result == "expired" then
                e.state.now = e.state.now + 64
                for _, t in ipairs(e.state.timers) do if t.delay == 63 then t.cb() end end
            elseif result == "cancelled" then
                e.FireEvent("CANCEL_LOOT_ROLL", 45)
            else
                e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
                drop(e)
            end
            eq(#updates, 2, result)
            eq(updates[2].copper, result == "won" and 24000 or 20000)
            eq(updates[2].bestCopper, updates[2].copper)
            eq(updates[2].pending, nil)
            eq(n.Tracker.GetStats().gross, 0)
            eq(next(n.db.session.items), nil)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Mine keeps real-time drops across corpse runs and partial visits without counting idle doors early", function()
        for _, mode in ipairs({ "ghost", "partial", "empty", "short" }) do
            local e, _, updates = ready()
            local ghost = mode == "ghost" or mode == "short"
            zone(e, 209)
            if mode ~= "empty" then money(e, 5) end
            e.state.deadOrGhost = ghost
            leave(e, ghost and 1700 or 10)
            eq(#updates, 0)
            e.state.now = e.state.now + (ghost and (mode == "short" and 900 or 901) or 3500)
            e.state.deadOrGhost = false
            zone(e, 209)
            money(e, 3)
            leave(e, ghost and 1550 or 100)
            eq(#updates, 1, mode)
            eq(updates[1].bestCopper, mode ~= "empty" and 80000 or nil, mode)
            eq(updates[1].seconds, ghost and 3250 or mode == "partial" and 110 or 100, mode)
            eq(updates[1].copper, mode == "empty" and 30000 or 80000, mode)
        end
    end)

    test("Mine can withdraw a seeded visit after a missed pull without constructing a historical hour", function()
        for _, missed in ipairs({ false, true }) do
            local e, n = boot({ playerGUID = "Player-1-A" })
            n.Tracker.StartSession()
            zone(e, 209)
            money(e, 5)
            leave(e, 120)
            local updates, _, initial = bind(e, "first", true)
            eq(initial.runs, 1)
            eq(initial.copper, 50000)
            eq(initial.seconds, 120)
            e.state.now = e.state.now + 10
            zone(e, 209)
            if missed then n.Tracker.PauseSession() end
            money(e, 3)
            if missed then n.Tracker.StartSession() end
            leave(e, 3500)
            eq(#updates, 1)
            eq(updates[1].runs, missed and 0 or 1)
            eq(updates[1].copper, missed and 0 or 80000)
            eq(updates[1].seconds, missed and 0 or 3620)
            eq(updates[1].bestCopper, nil)
        end
    end)

    test("Mine waits for the next copy when first enabled during an already reopened visit", function()
        local e, n = boot({ playerGUID = "Player-1-A" })
        n.Tracker.StartSession()
        zone(e, 209)
        money(e, 5)
        leave(e, 120)
        zone(e, 209)
        money(e, 3)
        local updates, _, initial = bind(e, "first", true)
        eq(initial.runs, 0)
        leave(e, 60)
        eq(#updates, 0)
        reset(e)
        zone(e, 209)
        money(e, 1)
        leave(e, 60)
        eq(updates[1].copper, 10000)
    end)

    test("Mine never gives the reset character or another guild a parked farmer's visit", function()
        local e, n = ready()
        e.state.inGroup = true
        zone(e, 209)
        money(e, 5)
        e.state.now = e.state.now + 120
        e.FireEvent("PLAYER_LOGOUT")
        local alt = boot({ playerGUID = "Player-1-B", savedDB = n.db, now = e.state.now + 20 })
        alt.state.inGroup, alt.state.isLeader = true, true
        local updates, _, initial = bind(alt, "other", true)
        eq(initial.runs, 0)
        reset(alt)
        eq(n.db.activeInstances["Player-1-A"].resetOffline, true)
        eq(#updates, 0)
        alt.FireEvent("PLAYER_LOGOUT")
        local main = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, now = e.state.now + 40 })
        zone(main, 209)
        main.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        local switched, _, empty = bind(main, "other", true)
        eq(empty.runs, 0)
        money(main, 3)
        leave(main, 120)
        eq(#switched, 0)
        reset(main)
        zone(main, 209)
        money(main, 2)
        leave(main, 120)
        eq(switched[1].copper, 20000)
        eq(switched[1].runs, 1)
    end)

    test("Mine preserves the old exit when the first pull after an alt reset beats guild confirmation", function()
        for _, mode in ipairs({ "same", "other", "restart", "reload" }) do
            local e, n = ready()
            e.state.inGroup = true
            zone(e, 209)
            money(e, 5)
            e.state.now = e.state.now + 120
            e.FireEvent("PLAYER_LOGOUT")
            local alt = boot({ playerGUID = "Player-1-B", savedDB = n.db, now = e.state.now + 20 })
            alt.state.inGroup, alt.state.isLeader = true, true
            reset(alt)
            eq(n.db.activeInstances["Player-1-A"].resetOffline, true)
            alt.FireEvent("PLAYER_LOGOUT")
            local function login(after)
                local main = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, now = e.state.now + after })
                zone(main, 209)
                main.FireEvent("PLAYER_ENTERING_WORLD", true, false)
                return main
            end
            local main = login(40)
            money(main, 3)
            if mode == "reload" then
                main.FireEvent("PLAYER_LOGOUT")
                main = login(50)
            end
            local updates, _, initial = bind(main, mode == "other" and "other" or "guild", mode == "restart")
            local keep = mode == "same" or mode == "reload"
            eq(initial.runs, keep and 1 or 0, mode)
            eq(initial.seconds, keep and 120 or 0, mode)
            eq(initial.copper, keep and 50000 or 0, mode)
            leave(main, 120)
            eq(#updates, 0)
            reset(main)
            zone(main, 209)
            money(main, 2)
            leave(main, 3400)
            eq(updates[1].copper, initial.copper + 20000)
            eq(updates[1].runs, initial.runs + 1)
            eq(updates[1].bestCopper, nil)
        end
    end)

    test("Mine extends a measured visit across New or manual pause only when Start preceded the first pull", function()
        for _, mode in ipairs({ "new", "manual", "missed", "missedReady" }) do
            local e, n, updates = ready()
            zone(e, 209)
            money(e, 10)
            leave(e, 1800)
            if mode == "new" or mode == "missedReady" then n.Tracker.NewSession() else n.Tracker.PauseSession() end
            zone(e, 209)
            local missed = mode == "missed" or mode == "missedReady"
            if missed then e.FireEvent("PLAYER_REGEN_DISABLED") end
            n.HandleSlash("start")
            eq(n.Tracker.GetRunState().measured, false, mode)
            money(e, 3)
            leave(e, 1800)
            eq(n.db.runHistory[1].measured, false)
            eq(updates[2].runs, missed and 0 or 1, mode)
            eq(updates[2].seconds, missed and 0 or 3600, mode)
            eq(updates[2].copper, missed and 0 or 130000, mode)
            eq(updates[2].bestCopper, not missed and 130000 or nil, mode)
        end
    end)

    test("Mine keeps the original visit through a quiet return after New and Start", function()
        local e, n, updates = ready()
        zone(e, 209)
        money(e, 10)
        leave(e, 1800)
        n.Tracker.NewSession()
        zone(e, 209)
        n.HandleSlash("start")
        leave(e, 30)
        eq(n.db.runHistory[1].measured, false)
        eq(updates[2].runs, 1)
        eq(updates[2].copper, 100000)
        eq(updates[2].seconds, 1830)
    end)

    test("Mine remembers unverified rolls across cleanup and reload and releases ordinary losses", function()
        for _, mode in ipairs({ "expiredWin", "reloadWin", "reloadOpen", "afterExit", "lost", "cancelled", "expiredLoss" }) do
            local e, n, updates = ready()
            zone(e, 209)
            money(e, 5)
            e.state.now = e.state.now + 1800
            e.GetLootRollItemLink = function() return link end
            e.FireEvent("START_LOOT_ROLL", 45, 60000)
            if mode == "expiredWin" or mode == "reloadWin" then e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false) end
            local complete = mode == "lost" or mode == "cancelled" or mode == "expiredLoss"
            if mode == "cancelled" then e.FireEvent("CANCEL_LOOT_ROLL", 45) end
            if mode == "expiredWin" or mode == "expiredLoss" then
                e.state.now = e.state.now + 70
                n.Tracker.AwaitingLoot(n.db.session)
                eq(next(n.TrackerState.rolls), nil)
            end
            if mode == "reloadWin" or mode == "reloadOpen" then
                e.FireEvent("PLAYER_LOGOUT")
                e = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, now = e.state.now + 10 })
                zone(e, 209)
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                updates = bind(e)
            end
            if mode == "afterExit" then
                e.GetLootRollItemLink = function() return link end
                e.FireEvent("START_LOOT_ROLL", 45, 3600000)
                e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
            end
            leave(e, 1800)
            local finish = updates[1]
            if mode == "afterExit" then
                e.FireEvent("PLAYER_LOGOUT")
                e = boot({ playerGUID = "Player-1-A", savedDB = n.db, now = e.state.now + 10 })
                local _, _, current = bind(e)
                finish = current
            end
            eq(finish.copper, 50000, mode)
            eq(finish.bestCopper, complete and 50000 or nil, mode)
            eq(finish.pending, not complete and 1 or nil, mode)
        end
    end)

    test("Mine keeps one pending contribution as a roll becomes an unpriced receipt", function()
        local e, n, updates = ready()
        zone(e, 209)
        money(e, 5)
        e.state.now = e.state.now + 3599
        e.GetLootRollItemLink = function() return link end
        e.FireEvent("START_LOOT_ROLL", 45, 60000)
        e.FireEvent("START_LOOT_ROLL", 46, 60000)
        e.FireEvent("CANCEL_LOOT_ROLL", 46)
        leave(e, 1)
        eq(updates[1].pending, 1)
        e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
        drop(e)
        eq(#updates, 1)
        price(e, 4000)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true)
        eq(updates[2].pending, nil)
        eq(updates[2].copper, 54000)
        eq(updates[2].bestCopper, 54000)
        eq(next(n.Diagnostics), nil)
    end)

    test("Mine lets an unresolved win leave the hour without removing its local warning", function()
        local e, _, updates = ready()
        zone(e, 209)
        local start = e.state.now
        e.GetLootRollItemLink = function() return link end
        e.FireEvent("START_LOOT_ROLL", 45, 60000)
        e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
        money(e, 10)
        e.state.now = start + 5
        money(e, 3)
        leave(e, 3596)
        eq(updates[1].copper, 130000)
        eq(updates[1].pending, 1)
        eq(updates[1].bestCopper, 30000)
        eq(updates[1].bestEnd, start + 3601)
    end)

    test("Mine hour matches a per-second scan with overlapping unknown prices", function()
        local _, n = boot()
        local seed = 43
        local function random(limit)
            seed = (seed * 16807) % 2147483647
            return seed % limit
        end
        for i = 1, 150 do
            local book, stop = {}, 3600 + random(5400)
            local w = n.MineHour.Extend(book, 0, stop)
            for _ = 1, 80 do w.coins[random(stop)] = random(20000) end
            for _ = 1, random(4) do w.missing[random(stop)] = 1 end
            local total, gaps, best, finish = 0, 0
            for at = 0, stop - 1 do
                total = total + (w.coins[at] or 0) - (w.coins[at - 3600] or 0)
                gaps = gaps + (w.missing[at] or 0) - (w.missing[at - 3600] or 0)
                if at >= 3599 and gaps == 0 and (not best or total > best) then best, finish = total, at + 1 end
            end
            n.MineHour.Check(book, 3600, stop)
            eq(book.bestCopper, best, i)
            eq(book.bestEnd, finish, i)
        end
    end)

    test("Mine tracks best hour across a 5-run lockout wait and settles when 60 minutes pass", function()
        local e, _, updates = ready()
        local start = e.state.now
        for i = 1, 5 do
            if i > 1 then reset(e, 30) end
            zone(e, 209)
            e.state.now = e.state.now + 60
            money(e, 12)
            leave(e, 400)
        end
        -- Five fast runs finish in ~40 minutes: not a full hour yet.
        eq(#updates, 5)
        eq(updates[5].runs, 5)
        eq(updates[5].copper, 600000)
        eq(updates[5].bestCopper, nil)
        -- Waiting out the 20-minute 5/h lockout settles the hour at start + 3600.
        local settleCb
        for _, timer in ipairs(e.state.timers) do
            if timer.delay == start + 3600 - e.state.now then settleCb = timer.cb end
        end
        assert(settleCb ~= nil, "expected settle timer for start + 3600")
        -- Waking 1 second early reschedules rather than settling early.
        e.state.now = start + 3599
        settleCb()
        eq(#updates, 5)
        local retryCb = e.state.timers[#e.state.timers].cb
        e.state.now = start + 3600
        retryCb()
        eq(#updates, 6)
        eq(updates[6].bestCopper, 600000)
        eq(updates[6].bestEnd, start + 3600)
        -- Run 6 right after the 20-minute lockout slides over Runs 2-6 instead of resetting.
        reset(e, 5)
        zone(e, 209)
        e.state.now = e.state.now + 60
        money(e, 20)
        leave(e, 400)
        eq(#updates, 7)
        eq(updates[7].runs, 6)
        eq(updates[7].bestCopper, 680000)
    end)

    test("Mine settles a completed 5-run lockout silently on next-day login and starts the next session fresh", function()
        local e, n, updates = ready()
        local start = e.state.now
        for i = 1, 5 do
            if i > 1 then reset(e, 30) end
            zone(e, 209)
            money(e, 15)
            leave(e, 450)
        end
        eq(updates[5].bestCopper, nil)
        e.FireEvent("PLAYER_LOGOUT")
        local nextDay, nextNS = boot({ playerGUID = "Player-1-A", savedDB = n.db, locale = "deDE", now = start + 86400 })
        nextNS.Tracker.StartSession()
        local later, _, initial = bind(nextDay)
        eq(#later, 0)
        eq(initial.bestCopper, 750000)
        eq(initial.bestEnd, start + 3600)
        -- Next day starts a fresh 60-minute window rather than settling 10 minutes into Run 1.
        reset(nextDay)
        zone(nextDay, 209)
        money(nextDay, 90)
        leave(nextDay, 600)
        eq(later[1].bestCopper, 750000)
        nextDay.state.now = nextDay.state.now + 3000
        nextDay.state.timers[#nextDay.state.timers].cb()
        eq(later[2].bestCopper, 900000)
    end)

    test("Mine preserves a real 60-minute window across a 23-minute break between runs", function()
        local e, _, updates = ready()
        zone(e, 209)
        money(e, 14)
        leave(e, 840)
        reset(e, 40)
        zone(e, 209)
        money(e, 15)
        leave(e, 780)
        reset(e, 1380)
        zone(e, 209)
        money(e, 28)
        leave(e, 1520)
        -- All three drops (0s, 880s, 3040s) fall inside the first 60 real minutes.
        eq(updates[3].bestCopper, 570000)
    end)

    test("Mine does not settle while a ZF visit is open and settles legacy saved windows on login", function()
        local e, _, updates = ready()
        local start = e.state.now
        zone(e, 209)
        money(e, 15)
        leave(e, 600)
        local settleCb = e.state.timers[#e.state.timers].cb
        reset(e, 2400)
        zone(e, 209)
        e.state.now = start + 3300
        money(e, 20)
        e.state.now = start + 3600
        settleCb()
        -- Still inside Run 2: timer must wait for commit so Run 2's loot counts in the same hour.
        eq(#updates, 1)
        leave(e, 100)
        eq(updates[2].bestCopper, 350000)
        eq(updates[2].bestEnd, start + 3600)

        -- Legacy 1.14.2 saved window (no origin/checked fields) settles cleanly on login.
        local legacy = {
            mine = {
                ["Player-1-A"] = {
                    scope = "guild",
                    guilds = {
                        guild = {
                            rev = 5, copper = 580000, seconds = 2400, runs = 5, pending = 0, waiting = {},
                            window = { first = start + 3600, stop = start + 2400, coins = { [start + 100] = 580000 }, missing = {} },
                        },
                    },
                },
            },
        }
        local upgraded = boot({ playerGUID = "Player-1-A", savedDB = legacy, locale = "deDE", now = start + 7200 })
        local _, _, initial = bind(upgraded)
        eq(initial.bestCopper, 580000)
        eq(initial.bestEnd, start + 3600)
    end)

    test("Mine ignores zero-copper hours, resolves idle missing items and rolls back settled withdrawals", function()
        local e, n, updates = ready()
        local start = e.state.now
        zone(e, 209)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        leave(e, 120)
        eq(#updates, 1)
        eq(updates[1].copper, 0)
        e.FireEvent("PLAYER_LOGOUT")
        local later = boot({ playerGUID = "Player-1-A", savedDB = n.db, locale = "deDE", now = start + 7200 })
        local _, _, initial = bind(later)
        eq(initial.bestCopper, nil)

        -- Unresolved price falls out while idle, then resolves later for the earlier window.
        local e2, _, u2 = ready()
        local s2 = e2.state.now
        zone(e2, 209)
        price(e2, nil)
        e2.state.now = s2 + 100
        drop(e2)
        e2.state.now = s2 + 300
        money(e2, 15)
        leave(e2, 300)
        local cb1 = e2.state.timers[#e2.state.timers].cb
        e2.state.now = s2 + 3600
        cb1()
        eq(#u2, 1)
        eq(u2[1].bestCopper, nil)
        local cb2 = e2.state.timers[#e2.state.timers].cb
        e2.state.now = s2 + 3701
        cb2()
        eq(#u2, 2)
        eq(u2[2].bestCopper, 150000)
        eq(u2[2].bestEnd, s2 + 3701)
        price(e2, 50000)
        e2.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true)
        eq(#u2, 3)
        eq(u2[3].bestCopper, 200000)
        eq(u2[3].bestEnd, s2 + 3600)

        -- Retracting the last visit after an idle settle still rolls back bestCopper.
        local e3, n3, u3 = ready()
        local s3 = e3.state.now
        zone(e3, 209)
        money(e3, 15)
        leave(e3, 600)
        local cb3 = e3.state.timers[#e3.state.timers].cb
        e3.state.now = s3 + 3600
        cb3()
        eq(u3[2].bestCopper, 150000)
        zone(e3, 209)
        n3.Tracker.PauseSession()
        money(e3, 1)
        n3.Tracker.StartSession()
        leave(e3, 60)
        eq(u3[3].runs, 0)
        eq(u3[3].bestCopper, nil)
    end)

    test("Mine settles cleanly after a 5/5 lockout bounce, empty door, or abandoned partial pull", function()
        -- 5/5 lockout bounce: both orders of error and zone-back settle cleanly at minute 60.
        for _, errorFirst in ipairs({ true, false }) do
            local e, n, updates = ready()
            local start = e.state.now
            for i = 1, 5 do
                if i > 1 then reset(e, 30) end
                zone(e, 209)
                money(e, 10)
                leave(e, 400)
            end
            reset(e, 30)
            zone(e, 209)
            if errorFirst then
                e.FireEvent("UI_ERROR_MESSAGE", 1, "Ihr habt in letzter Zeit zu viele Instanzen betreten.")
                zone(e)
            else
                zone(e)
                e.FireEvent("UI_ERROR_MESSAGE", 1, "Ihr habt in letzter Zeit zu viele Instanzen betreten.")
            end
            eq(#updates, 5, tostring(errorFirst))
            local settleCb
            local expectedDelay = start + 3600 - e.state.now
            for _, timer in ipairs(e.state.timers) do
                if timer.delay == expectedDelay then settleCb = timer.cb end
            end
            assert(settleCb ~= nil, "expected settle timer after bounce")
            e.state.now = start + 3600
            settleCb()
            eq(#updates, 6, tostring(errorFirst))
            eq(updates[6].bestCopper, 500000, tostring(errorFirst))
            eq(updates[6].bestEnd, start + 3600, tostring(errorFirst))
            eq(next(n.Diagnostics), nil, tostring(errorFirst))
        end

        -- Walking in without pulling and leaving, or logging out inside without pulling.
        for _, stayInside in ipairs({ false, true }) do
            local e2, n2 = ready()
            local s2 = e2.state.now
            for i = 1, 3 do
                if i > 1 then reset(e2, 30) end
                zone(e2, 209)
                money(e2, 12)
                leave(e2, 400)
            end
            reset(e2, 30)
            zone(e2, 209)
            if not stayInside then leave(e2, 20) end
            e2.FireEvent("PLAYER_LOGOUT")
            local later = boot({ playerGUID = "Player-1-A", savedDB = n2.db, skipWorld = true, now = s2 + 9000 })
            if stayInside then zone(later, 209) end
            later.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            local _, _, initial = bind(later)
            eq(initial.bestCopper, 360000, tostring(stayInside))
            eq(initial.bestEnd, s2 + 3600, tostring(stayInside))
        end

        -- Aborted <30s pull after 4 runs does not block or erase the completed hour.
        local e3, _, u3 = ready()
        local s3 = e3.state.now
        for i = 1, 4 do
            if i > 1 then reset(e3, 30) end
            zone(e3, 209)
            money(e3, 15)
            leave(e3, 400)
        end
        reset(e3, 30)
        zone(e3, 209)
        money(e3, 2)
        leave(e3, 20)
        eq(#u3, 4)
        e3.state.now = s3 + 3700
        reset(e3, 5)
        zone(e3, 209)
        money(e3, 5)
        leave(e3, 400)
        eq(u3[5].bestCopper, 600000)
        eq(u3[5].bestEnd, s3 + 3600)
    end)

    test("Mine keeps Run 5 and the sliding hour intact through a 2-account offline reset past minute 60", function()
        local function setupGroup(env)
            env.state.inGroup = true
            env.state.isLeader = false
            env.state.partyUnits.party1 = { name = "Leader", realm = "Two", guid = "Player-1-BEEF", isLeader = true }
            env.UnitIsConnected = function() return true end
            env.UnitPosition = function(unit)
                if unit == "party1" then return 1, 1, 0, 1 end
                return nil, nil, nil, 209
            end
        end
        local e, n = ready()
        local start = e.state.now
        setupGroup(e)
        for i = 1, 4 do
            if i > 1 then reset(e, 30) end
            zone(e, 209)
            e.state.now = e.state.now + 60
            money(e, 15)
            leave(e, 400)
        end
        reset(e, 30)
        zone(e, 209)
        e.state.now = e.state.now + 60
        money(e, 25)
        e.state.now = e.state.now + 360
        e.FireEvent("PLAYER_LOGOUT")
        local main, mns = boot({ playerGUID = "Player-1-A", savedDB = n.db, skipWorld = true, locale = "deDE", now = start + 3610 })
        setupGroup(main)
        zone(main, 209)
        main.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        local updates = bind(main)
        -- Advance watchLate ticks so the reset question opens, then confirm a fresh copy.
        for _ = 1, 6 do
            main.state.now = main.state.now + 1
            local pending = main.state.timers
            main.state.timers = {}
            for _, timer in ipairs(pending) do
                if timer.delay <= 2 then timer.cb() else main.state.timers[#main.state.timers + 1] = timer end
            end
        end
        assert(mns.Lockouts.LateReset() ~= nil, "expected late reset question")
        mns.Lockouts.AnswerLateReset(true)
        eq(updates[#updates].runs, 5)
        eq(updates[#updates].bestCopper, 850000)
        eq(updates[#updates].bestEnd, start + 3600)
        -- Run 6 slides across Runs 2-6 (45g + 25g + 20g = 90g).
        main.state.now = main.state.now + 60
        money(main, 20)
        leave(main, 400)
        eq(updates[#updates].runs, 6)
        eq(updates[#updates].bestCopper, 900000)
    end)

    test("Mine settles a legacy 1.14.2 window once without a 1-second loop and holds login settlement for cold prices", function()
        -- Legacy 1.14.2 window settled while coins still remain must not reschedule every second.
        local base = 1798500000
        local legacy = {
            mine = {
                ["Player-1-A"] = {
                    scope = "guild",
                    guilds = {
                        guild = {
                            rev = 5, copper = 580000, seconds = 2400, runs = 5, pending = 0, waiting = {},
                            window = { first = base + 3600, stop = base + 2400, coins = { [base + 1000] = 580000 }, missing = {} },
                        },
                    },
                },
            },
        }
        local e, n = boot({ playerGUID = "Player-1-A", savedDB = legacy, locale = "deDE", now = base + 3600 })
        local beforeTimers = #e.state.timers
        local _, _, initial = bind(e)
        eq(initial.bestCopper, 580000)
        eq(initial.bestEnd, base + 3600)
        eq(#e.state.timers, beforeTimers)
        eq(n.MineHour.NextDue(n.db.mine["Player-1-A"].guilds.guild.window), nil)

        -- Cold vendor price arriving even 20 seconds after next-day login still counts.
        local e2, n2 = ready()
        local s2 = e2.state.now
        zone(e2, 209)
        price(e2, nil)
        money(e2, 10)
        e2.state.now = s2 + 100
        drop(e2)
        leave(e2, 500)
        e2.FireEvent("PLAYER_LOGOUT")
        local nextDay, nextNS = boot({ playerGUID = "Player-1-A", savedDB = n2.db, locale = "deDE", now = s2 + 86400 })
        local updates, _, init2 = bind(nextDay)
        eq(init2.bestCopper, nil)
        nextDay.state.now = s2 + 86420
        price(nextDay, 20000)
        nextDay.FireEvent("ITEM_DATA_LOAD_RESULT", 9001, true)
        eq(#updates, 1)
        eq(updates[1].copper, 120000)
        eq(updates[1].bestCopper, 120000)
        eq(updates[1].bestEnd, s2 + 3600)
        eq(nextNS.db.mine["Player-1-A"].guilds.guild.window, nil)

        -- Timer firing during a non-ZF loading screen retries and settles once the map resolves.
        local e3, n3, u3 = ready()
        local s3 = e3.state.now
        zone(e3, 209)
        money(e3, 15)
        leave(e3, 600)
        local settleCb = e3.state.timers[#e3.state.timers].cb
        e3.state.now = s3 + 3600
        n3.Tracker.HoldMapActivity(true)
        settleCb()
        eq(#u3, 1)
        n3.Tracker.ResolveMap()
        eq(#u3, 2)
        eq(u3[2].bestCopper, 150000)
        eq(u3[2].bestEnd, s3 + 3600)
    end)

    test("Mine keeps continued partial pulls, legacy orphans, early post-login pulls and exit-second drops", function()
        -- Continued <30s partial pull spanning minute 60 keeps the sliding hour intact.
        local e, n, updates = ready()
        local start = e.state.now
        zone(e, 209)
        e.state.now = start + 120
        money(e, 5)
        leave(e, 480)
        reset(e, 2910)
        zone(e, 209)
        money(e, 2)
        leave(e, 10)
        local settleCb
        for _, timer in ipairs(e.state.timers) do
            if timer.delay == start + 3600 - e.state.now then settleCb = timer.cb end
        end
        assert(settleCb ~= nil, "expected settle timer during partial exit")
        e.state.now = start + 3600
        settleCb()
        eq(updates[#updates].bestCopper, 50000)
        e.state.now = start + 3610
        zone(e, 209)
        e.state.now = start + 3620
        money(e, 6)
        leave(e, 40)
        eq(updates[#updates].bestCopper, 130000)
        -- Withdrawing that continued visit must never leave bestCopper above total copper.
        zone(e, 209)
        n.Tracker.PauseSession()
        money(e, 1)
        n.Tracker.StartSession()
        leave(e, 60)
        eq(updates[#updates].copper, 50000)
        eq(updates[#updates].bestCopper, 50000)

        -- Waiting idle inside a fresh ZF copy before minute 60 still settles at minute 60.
        local eIdle, _, uIdle = ready()
        local sIdle = eIdle.state.now
        zone(eIdle, 209)
        money(eIdle, 10)
        leave(eIdle, 600)
        reset(eIdle, 2400)
        zone(eIdle, 209)
        local idleCb
        for _, timer in ipairs(eIdle.state.timers) do
            if timer.delay == sIdle + 3600 - eIdle.state.now then idleCb = timer.cb end
        end
        assert(idleCb ~= nil, "expected settle timer while waiting idle inside ZF")
        eIdle.state.now = sIdle + 3600
        idleCb()
        eq(#uIdle, 2)
        eq(uIdle[2].bestCopper, 100000)
        eq(uIdle[2].bestEnd, sIdle + 3600)

        -- Legacy 1.14.2 orphaned open visit (bounced 6th entry with open.left and no active run).
        local base = 1798500000
        local legacyOrphan = {
            mine = {
                ["Player-1-A"] = {
                    scope = "guild",
                    guilds = {
                        guild = {
                            rev = 5, copper = 500000, seconds = 2000, runs = 5, pending = 0, waiting = {},
                            open = { visit = 6, started = base + 2050, left = base + 2052, coins = {}, waiting = {} },
                            window = { first = base + 3600, stop = base + 2000, coins = { [base + 100] = 500000 }, missing = {} },
                        },
                    },
                },
            },
        }
        local e2 = boot({ playerGUID = "Player-1-A", savedDB = legacyOrphan, locale = "deDE", now = base + 86400 })
        local _, _, init2 = bind(e2)
        eq(init2.bestCopper, 500000)
        eq(init2.bestEnd, base + 3600)

        -- Pull right after login in ZF before Guild Tools binds still preserves an already-due hour.
        local e3, n3 = ready()
        local s3 = e3.state.now
        zone(e3, 209)
        money(e3, 50)
        leave(e3, 1800)
        reset(e3, 10)
        e3.FireEvent("PLAYER_LOGOUT")
        local relog = boot({ playerGUID = "Player-1-A", savedDB = n3.db, skipWorld = true, locale = "deDE", now = s3 + 3700 })
        zone(relog, 209)
        relog.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        relog.FireEvent("PLAYER_REGEN_DISABLED")
        local _, _, init3 = bind(relog)
        eq(init3.bestCopper, 500000)
        eq(init3.bestEnd, s3 + 3600)

        -- A drop in the exact same server second as exit still counts one second later.
        local e4, _, u4 = ready()
        local s4 = e4.state.now
        zone(e4, 209)
        money(e4, 5)
        e4.state.now = s4 + 3600
        money(e4, 8)
        leave(e4, 0)
        eq(u4[1].bestCopper, 50000)
        local nextCb = e4.state.timers[#e4.state.timers].cb
        e4.state.now = s4 + 3601
        nextCb()
        eq(u4[2].bestCopper, 80000)
        eq(u4[2].bestEnd, s4 + 3601)
    end)
end
