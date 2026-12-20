-- Order matters when loot, a portal transition and the idle flag arrive together.
return function(test, eq, boot)
    local link = "|cff0070dd|Hitem:9911::::::::60:::::::|h[Roll reward]|h|r"
    local function setup()
        local e, n = boot({ locale = "enUS", now = 1700760000 })
        n.db.hud.autoPauseIdle = true
        e.state.items[9911] = { id = 9911, name = "Roll reward", link = link, quality = 3,
            sellPrice = 50000, classID = 4, subClassID = 1, bindType = 1 }
        n.Tracker.StartSession()
        return e, n
    end

    local function zone(e, id)
        local s = e.state
        s.inInstance, s.instanceID = id ~= nil, id or 0
        s.instanceType = id == 409 and "raid" or id and "party" or "none"
        s.instanceName = id == 409 and "Molten Core" or id == 230 and "Blackrock Depths" or id and "Zul'Farrak" or ""
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
    end

    local function afk(e, n)
        e.state.afk = true
        n.Tracker.CheckIdleAutoPause()
        eq(n.db.session.autoPauseReason, "afk")
    end

    test("First loot before the AFK event resumes tracking before it records activity", function()
        local e, n = setup()
        afk(e, n)
        zone(e, 209)
        eq(n.db.run.sessionPaused, true)
        e.state.afk = false
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        eq(n.db.session.running, true)
        eq(n.db.run.missedActivity, nil)
        eq(n.db.run.measured, true)
        e.state.now = e.state.now + 120
        zone(e)
        eq(n.db.runHistory[1].copper, 50000)
        eq(n.db.session.runsCompleted, 1)
    end)

    test("A late roll after AFK still belongs to the finished dungeon", function()
        local e, n = setup()
        zone(e, 209)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 120
        e.GetLootRollItemLink = function() return link end
        e.FireEvent("START_LOOT_ROLL", 45, 60000)
        zone(e)
        eq(n.db.runHistory[1].copper, 0)
        afk(e, n)
        e.state.afk = false
        e.FireEvent("LOOT_ITEM_ROLL_WON", link, 1, 1, 99, false)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        eq(n.db.session.running, true)
        eq(n.db.runHistory[1].copper, 50000)
        eq(n.db.session.items[n.Tracker.ItemKey(link, 9911)].zoneCounts["inst:209"], 1)
    end)

    local function walkBack()
        local e, n = setup()
        zone(e, 209)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 120
        e.state.deadOrGhost = true
        zone(e)
        n.Tracker.PauseSession()
        eq(n.db.run.corpsePaused, true)
        return e, n
    end

    test("A relog during the corpse run does not freeze a manually paused timer", function()
        local e, n = walkBack()
        e.FireEvent("PLAYER_LOGOUT")
        e, n = boot({ savedDB = n.db, locale = "enUS", now = e.state.now + 30, skipWorld = true })
        e.state.deadOrGhost = true
        e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        eq(n.db.run.corpsePaused, true)
        zone(e, 209)
        e.state.deadOrGhost = false
        n.Tracker.StartSession()
        e.state.now = e.state.now + 100
        eq(n.Tracker.GetRunState().elapsed, 220)
        eq(n.db.run.loggedOutAt, nil)
    end)

    test("A fresh copy after a corpse run starts its own clock even while paused", function()
        local e, n = walkBack()
        e.state.now = e.state.now + 3700
        e.state.deadOrGhost = false
        zone(e, 209)
        n.Tracker.StartSession()
        e.state.now = e.state.now + 100
        eq(n.db.run.corpsePaused, false)
        eq(n.Tracker.GetRunState().elapsed, 100)
    end)

    test("An instance portal closes the previous visit before entering a new or known copy", function()
        local e, n = setup()
        zone(e, 230)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 180
        zone(e, 409)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 60
        zone(e, 230)
        eq(n.db.run.continuation, true)
        eq(n.db.run.measured, false)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 35
        zone(e, 409)
        eq(n.db.run.continuation, true)
        zone(e)
        eq(#n.db.lockouts, 2)
        for _, entry in ipairs(n.db.lockouts) do
            eq(entry.dirty, true)
            eq(entry.wasInGroup, false)
        end
        eq(n.db.bestRuns["230"].bestSec, 180)
        eq(n.db.lifetime.zones["inst:230"].measuredRuns, 1)
    end)

    test("A final pause without missed activity keeps a measured run in the session count", function()
        for _, kind in ipairs({ "manual", "afk", "new", "missed" }) do
            local e, n = setup()
            zone(e, 209)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 120
            if kind == "afk" then afk(e, n) else n.Tracker.PauseSession() end
            if kind == "missed" then e.FireEvent("PLAYER_REGEN_DISABLED") end
            if kind == "new" then n.Tracker.ResetSession(false) end
            zone(e)
            local counted = kind == "manual" or kind == "afk"
            eq(n.db.session.runsCompleted, counted and 1 or 0, kind)
            if counted then eq(n.db.runHistory[1].measured, true) end
        end
    end)

    test("New followed by Start keeps a run already in progress out of the new session count", function()
        for _, start in ipairs({ true, false }) do
            local e, n = setup()
            local original = n.db.session.startedAt
            zone(e, 209)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 120
            n.Tracker.ResetSession(start)
            e.state.now = e.state.now + 5
            n.Tracker.StartSession()
            zone(e)
            eq(n.db.session.runsCompleted, 0)
            eq(n.db.runHistory[1].sessionStart, original)
            eq(n.db.lifetime.zones["inst:209"].measuredRuns, 1)
        end
    end)

    test("Resuming or starting over inside an old copy keeps the partial run label", function()
        for _, reset in ipairs({ false, true }) do
            local e, n = setup()
            zone(e, 209)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 120
            zone(e)
            n.Tracker.PauseSession()
            zone(e, 209)
            eq(n.db.run.continuation, true)
            if reset then n.Tracker.ResetSession(true) else n.Tracker.StartSession() end
            eq(n.Tracker.GetRunState().measured, false)
        end
    end)
end
