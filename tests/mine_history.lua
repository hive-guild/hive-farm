return function(test, eq, boot)
    local function run(n, visit)
        return { owner = n.CharKey(), visit = visit, measured = true, instanceID = 209,
            at = n.Now() - 10, duration = 1800, confirmed = 1000000, copper = 3000000 }
    end

    test("Mine seeds only owned visits once, without an AH estimate, best hour or live event", function()
        local e, n = boot({ playerGUID = "Player-1-A" })
        local log = n.db.runHistory
        for i = 1, 21 do log[i] = run(n, i) end
        log[3].owner = "other"
        log[4].owner, log[4].char = nil, select(2, n.CharKey())
        log[5].instanceID = 349
        log[6].measured = false
        log[7].missedActivity = true
        log[8].excludedFromStats = true
        log[9].partial = true
        log[10].visit = 2
        log[11].confirmed = 0 / 0
        log[12].confirmed = 4000000
        log[13].duration = -1
        log[14].at = n.Now() + 10
        log[15].visit = nil
        log[16].visit = 6
        log[17].owner = nil
        log[18].duration = nil
        log[19].confirmed = nil
        log[20].confirmed = 0
        local count = 0
        local function changed() count = count + 1 end
        local subscribe = e.HIVEFarmAPI.v1.SubscribeZF
        local stop, first = subscribe("one", changed, true)
        eq(first.runs, 3)
        eq(first.seconds, 5400)
        eq(first.copper, 2000000)
        eq(first.bestCopper, nil)
        eq(first.bestEnd, nil)
        stop(true)
        local _, again = subscribe("one", changed, true)
        eq(again.runs, 3)
        eq(again.copper, first.copper)
        local _, other = subscribe("other", changed, true)
        eq(other.runs, 0)
        eq(count, 0)
    end)

    test("Mine never backfills across a gap in consent, even after an empty first import", function()
        local e, n = boot({ playerGUID = "Player-1-A" })
        local subscribe = e.HIVEFarmAPI.v1.SubscribeZF
        local stop, empty = subscribe("one", function() end, true)
        eq(empty.runs, 0)
        stop(true)
        n.db.runHistory[1] = run(n, 12)
        local _, after = subscribe("one", function() end, true)
        eq(after.runs, 0)
    end)

    test("Mine rejects ambiguous first names even after Farm migrates an older ledger to a GUID", function()
        local _, n = boot({ player = "Robert" })
        n.db.runHistory[1] = run(n, 12)
        local e, nextNS = boot({ player = "Robert", playerGUID = "Player-10-BBB", savedDB = n.db })
        eq(nextNS.db.runHistory[1].owner, "Player-10-BBB")
        local _, first = e.HIVEFarmAPI.v1.SubscribeZF("one", function() end, true)
        eq(first.runs, 0)
    end)

    test("Mine skips the history import when a previous permission left no recoverable totals", function()
        local e, n = boot({ playerGUID = "Player-1-A" })
        n.db.runHistory[1] = run(n, 12)
        local _, first = e.HIVEFarmAPI.v1.SubscribeZF("one", function() end, true, {})
        eq(first.runs, 0)
    end)

    test("Mine refuses an inferred owner on a resumed run even when the final leg has a GUID", function()
        for _, mode in ipairs({ "blank", "missing", "inferred" }) do
            local realm = mode == "blank" and "" or "Realm"
            local function enter(e)
                e.state.inInstance, e.state.instanceType = true, "party"
                e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
                e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            end
            local e, n = boot({ charName = "Shared", realm = realm, skipWorld = true })
            n.Tracker.StartSession()
            enter(e)
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
            e.state.now = e.state.now + 120
            e.FireEvent("PLAYER_LOGOUT")
            if mode ~= "blank" then n.db.run.owner = nil end
            if mode == "inferred" then n.db.activeInstances = {} end
            local main, current = boot({ playerGUID = "Player-1-A", charName = "Shared", realm = realm,
                savedDB = n.db, skipWorld = true, now = e.state.now + 30 })
            enter(main)
            main.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 3 Gold.")
            main.state.now = main.state.now + 120
            main.state.inInstance, main.state.instanceType = false, "none"
            main.FireEvent("ZONE_CHANGED_NEW_AREA")
            local hist = current.db.runHistory[1]
            eq(hist.confirmed, 80000, mode)
            eq(hist.unverifiedOwner, true, mode)
            local _, first = main.HIVEFarmAPI.v1.SubscribeZF("one", function() end, true)
            eq(first.runs, 0, mode)
        end
    end)

    test("Archive is scoped to the verified owner, rolls back a bounce and respects history removal", function()
        local e, n = boot({ playerGUID = "Player-1-A" })
        local other = run(n, 1)
        other.owner = "Player-1-B"
        n.MineHistory.Archive(other)
        local rejected = run(n, 2)
        rejected.missedActivity = true
        n.MineHistory.Archive(rejected)
        local row = run(n, 3)
        local held = n.MineHistory.Archive(row)
        n.MineHistory.Restore(row, held)
        n.db.runHistory = { row }
        local stop, first = e.HIVEFarmAPI.v1.SubscribeZF("one", function() end, true)
        eq(first.runs, 1)
        eq(first.copper, 1000000)
        eq(n.db.zfArchive[other.owner].runs, 1)
        stop(true)
        n.MineHistory.Archive(run(n, 4))
        eq(n.db.zfArchive[n.CharKey()], nil)
        n.Tracker.ClearRunHistory()
        eq(n.db.zfArchive, nil)
        n.MineHistory.Archive(other)
        n.Tracker.ResetLifetime()
        eq(n.db.zfArchive, nil)
    end)
end
