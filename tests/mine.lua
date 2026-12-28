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

    test("Mine uses a real hour across resets, a short break, and a quiet pause", function()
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
        reset(e, 901)
        zone(e, 209)
        money(e, 10)
        leave(e, 3599)
        eq(updates[3].bestCopper, 70000)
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
        reset(e, 901)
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

    test("Mine keeps active seconds across an overnight logout without manufacturing an hour", function()
        for _, before in ipairs({ 150, 3600 }) do
            local e, n = ready()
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
            eq(updates[1].bestCopper, before == 3600 and 200000 or nil)
            eq(updates[1].bestEnd, before == 3600 and e.state.now or nil)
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

    test("Mine splits long trips outside even when the previous door did not finish a run", function()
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
            eq(updates[1].bestCopper, mode == "short" and 80000 or nil, mode)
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
end
