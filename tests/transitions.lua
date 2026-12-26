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
        eq(n.db.session.running, false, "the roll doesn't start the clock outside")
        eq(n.db.session.autoPauseReason, "outside")
        eq(n.db.runHistory[1].copper, 50000)
        eq(n.db.session.items[n.Tracker.ItemKey(link, 9911)].zoneCounts["inst:209"], 1)
    end)

    local function tick(e, sec)
        e.state.now = e.state.now + (sec or 1)
        for _, t in ipairs(e.state.tickers) do t.cb() end
    end

    local function rest(e, on)
        e.state.resting = on
        e.FireEvent("PLAYER_UPDATE_RESTING")
    end

    test("Leaving a dungeon pauses the session and only the next dungeon goes on by itself", function()
        local e, n = setup()
        local s = n.db.session
        zone(e, 209)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        tick(e, 300)
        zone(e)
        eq(s.running, false)
        eq(s.autoPauseReason, "outside")
        eq(s.runsCompleted, 1, "the run still counts")
        eq(n.db.runHistory[1].measured, true)
        eq(n.Tracker.GetElapsed(), 300)
        -- Everything that used to start the clock out in the world
        local function waits(what)
            tick(e, 30)
            e.FireEvent("ZONE_CHANGED")
            eq(s.running, false, what)
            eq(n.Tracker.GetElapsed(), 300, what)
        end
        waits("just outside")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        e.FireEvent("CHAT_MSG_MONEY", "You loot 5 Gold.")
        waits("a mob on the way")
        eq(s.rawCopper, 0)
        eq(next(s.items), nil)
        rest(e, true)
        eq(s.autoPauseReason, "resting")
        rest(e, false)
        waits("out of town")
        eq(s.autoPauseReason, "outside")
        afk(e, n)
        e.state.afk = false
        e.FireEvent("PLAYER_FLAGS_CHANGED", "player")
        waits("back from AFK")
        e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
        waits("after the reset")
        zone(e, 209)
        eq(s.running, true, "inside it goes on")
        eq(s.autoPauseReason, nil)
        eq(n.db.run.measured, true, "and the new run is timed from the door")
        eq(n.db.run.sessionPaused, false)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        tick(e, 200)
        zone(e)
        eq(n.Tracker.GetElapsed(), 500)
        eq(s.runsCompleted, 2)
    end)

    test("Start in town never runs off in the open world, it waits for a drop or a dungeon", function()
        for _, first in ipairs({ "loot", "dungeon" }) do
            local e, n = setup()
            local s = n.db.session
            rest(e, true)
            eq(s.autoPauseReason, "resting")
            rest(e, false)
            tick(e, 60)
            eq(s.running, false, first)
            eq(s.autoPauseReason, "loot")
            eq(n.Tracker.GetElapsed(), 0)
            if first == "loot" then e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.") else zone(e, 209) end
            eq(s.running, true, first)
            eq(s.rawCopper, first == "loot" and 10000 or 0)
        end
        -- Someone farming out in the world goes AFK at the spot and comes back to it.
        local e, n = setup()
        afk(e, n)
        e.state.afk = false
        e.FireEvent("PLAYER_FLAGS_CHANGED", "player")
        eq(n.db.session.running, true)
    end)

    test("A session parked in town by 1.5.1 doesn't run off after the update either", function()
        local e, n = setup()
        rest(e, true)
        n.db.session.parked, n.db.session.inDungeon = nil, nil
        e.FireEvent("PLAYER_LOGOUT")
        local e2, n2 = boot({ locale = "enUS", now = e.state.now + 20, savedDB = n.db, resting = true })
        e2.state.resting = true
        e2.FireEvent("PLAYER_UPDATE_RESTING")
        rest(e2, false)
        tick(e2, 60)
        eq(n2.db.session.running, false)
        eq(n2.db.session.autoPauseReason, "loot")
        zone(e2, 209)
        eq(n2.db.session.running, true)
    end)

    test("Switching the automatic pause off between two runs counts from there on", function()
        for _, town in ipairs({ false, true }) do
            local e, n = setup()
            local s = n.db.session
            zone(e, 209)
            tick(e, 60)
            zone(e)
            if town then rest(e, true) end
            tick(e, 60)
            n.db.hud.autoPauseIdle = false
            n.Tracker.CheckIdleAutoPause()
            eq(s.running, true)
            tick(e, 30)
            zone(e, 209)
            e.FireEvent("CHAT_MSG_MONEY", "You loot 50 Silver.")
            eq(s.running, true)
            eq(s.rawCopper, 5000)
            eq(n.Tracker.GetElapsed(), 90)
        end
    end)

    test("A ghost back from AFK keeps the clock going, a death out in the world doesn't start it", function()
        local e, n = setup()
        local s = n.db.session
        zone(e, 209)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        tick(e, 60)
        e.state.deadOrGhost = true
        zone(e)
        afk(e, n)
        tick(e, 100)
        e.state.afk = false
        e.FireEvent("PLAYER_FLAGS_CHANGED", "player")
        eq(s.running, true)
        tick(e, 30)
        eq(n.Tracker.GetElapsed(), 90)
        e.state.deadOrGhost = false
        zone(e, 209)
        zone(e)
        eq(s.autoPauseReason, "outside")
        e.state.deadOrGhost = true
        afk(e, n)
        e.state.afk = false
        e.FireEvent("PLAYER_FLAGS_CHANGED", "player")
        eq(s.autoPauseReason, "outside")
    end)

    test("Resume in town keeps a dungeon session a dungeon session", function()
        local e, n = setup()
        local s = n.db.session
        zone(e, 209)
        tick(e, 60)
        zone(e)
        rest(e, true)
        n.Tracker.TogglePause()
        tick(e, 1)
        eq(s.autoPauseReason, "resting")
        rest(e, false)
        e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver.")
        eq(s.running, false)
        eq(s.autoPauseReason, "outside")
        zone(e, 209)
        eq(s.running, true)
    end)

    test("Your own clam doesn't start a session that waits for its first drop", function()
        local e, n = setup()
        rest(e, true)
        rest(e, false)
        e.FireEvent("LOOT_OPENED", true, true)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        eq(n.db.session.autoPauseReason, "loot")
        e.FireEvent("LOOT_CLOSED")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        eq(n.db.session.running, true)
    end)

    test("A click outside farms on in the world until the next dungeon is left again", function()
        local e, n = setup()
        local s = n.db.session
        zone(e, 209)
        tick(e, 60)
        zone(e)
        n.Tracker.TogglePause()
        tick(e, 60)
        eq(s.running, true)
        eq(n.Tracker.GetElapsed(), 120)
        zone(e, 209)
        eq(s.running, true)
        zone(e)
        eq(s.autoPauseReason, "outside")
    end)

    test("A pause by hand outlasts every door, and without the option nothing pauses", function()
        local e, n = setup()
        local s = n.db.session
        zone(e, 209)
        n.Tracker.TogglePause()
        zone(e)
        eq(s.autoPauseReason, nil)
        zone(e, 209)
        rest(e, false)
        tick(e, 5)
        eq(s.running, false)
        e, n = setup()
        n.db.hud.autoPauseIdle = false
        zone(e, 209)
        zone(e)
        tick(e, 60)
        eq(n.db.session.running, true)
    end)

    test("The corpse run keeps counting, a spirit healer ends it", function()
        for _, healer in ipairs({ false, true }) do
            local e, n = setup()
            local s = n.db.session
            zone(e, 209)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            tick(e, 100)
            e.state.deadOrGhost = true
            zone(e)
            tick(e, 50)
            eq(s.running, true, "the way back belongs to the farm")
            e.state.deadOrGhost = false
            if healer then
                tick(e, 1)
                eq(s.autoPauseReason, "outside")
                eq(n.Tracker.GetElapsed(), 151)
            end
            zone(e, 209)
            eq(s.running, true)
            eq(n.db.run.corpsePaused, false)
            assert(n.db.run.resumedAt, "the run timer goes on")
        end
    end)

    test("A reload outside keeps the session waiting for the next dungeon", function()
        local e, n = setup()
        zone(e, 209)
        tick(e, 60)
        zone(e)
        e.FireEvent("PLAYER_LOGOUT")
        local e2, n2 = boot({ locale = "enUS", now = e.state.now + 20, savedDB = n.db })
        local s = n2.db.session
        tick(e2, 5)
        eq(s.running, false)
        eq(s.autoPauseReason, "outside")
        zone(e2, 209)
        eq(s.running, true)
        eq(n2.Tracker.GetElapsed(), 60)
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
        eq(n.db.run.measured, true)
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
        eq(n.db.bestRuns["230"].bestSec, 215)
        eq(n.db.lifetime.zones["inst:230"].measuredSec, 215)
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

    test("New inside a dungeon keeps a running farm going, through every button and state", function()
        local function press(e, n, where)
            local btn
            if where == "hud" then
                for _, f in ipairs(e.state.frames) do if f.newBtn and f.ctrlBlock then btn = f.newBtn end end
            else
                n.Window.Show("session")
                for _, f in ipairs(e.state.frames) do if f.newBtn and f.lootBox then btn = f.newBtn end end
            end
            btn:Click()
            btn:Click()
        end
        for _, where in ipairs({ "hud", "window" }) do
            for _, kind in ipairs({ "running", "afk", "ghost", "manual", "manual-auto", "world" }) do
                local label = where .. " " .. kind
                local e, n = setup()
                n.db.hud.autoPauseIdle = true
                n.HUD.SetShown(true)
                n.HUD.SetMode("compact")
                if kind ~= "world" then zone(e, 209) end
                e.FireEvent("PLAYER_REGEN_DISABLED")
                e.state.now = e.state.now + 120
                if kind == "afk" then afk(e, n) end
                if kind == "ghost" then
                    e.state.deadOrGhost = true
                    zone(e)
                    eq(n.db.run.corpsePaused, true, label)
                end
                if kind == "manual" or kind == "manual-auto" then n.Tracker.PauseSession() end
                if kind == "manual-auto" then n.db.hud.autoStart = true end
                local old, clock = n.db.session, n.Tracker.GetRunState().elapsed
                press(e, n, where)
                assert(n.db.session ~= old, label .. ": a new session")
                local goesOn = kind ~= "manual" and kind ~= "world"
                eq(n.db.session.running, goesOn, label)
                eq(n.db.session.inDungeon, goesOn or nil, label)
                eq(n.Tracker.GetStats().elapsed, 0, label)
                if goesOn then
                    if kind == "ghost" then
                        n.Tracker.CheckIdleAutoPause()
                        eq(n.db.session.running, true, label .. ": the corpse run counts")
                        e.state.deadOrGhost = false
                        zone(e, 209)
                    else
                        eq(n.Tracker.GetRunState().elapsed, clock, label .. ": the run keeps its clock")
                    end
                    e.state.afk = false
                    e.state.now = e.state.now + 30
                    e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold")
                    eq(n.Tracker.GetStats().elapsed, 30, label)
                    eq(n.Tracker.GetStats().rawCopper, 20000, label .. ": loot counts without Start")
                    zone(e)
                    eq(n.db.session.autoPauseReason, "outside", label)
                    eq(n.db.session.runsCompleted, 0, label .. ": the run began in the last session")
                    zone(e, 349)
                    eq(n.db.session.running, true, label .. ": and on in the next dungeon")
                end
            end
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
