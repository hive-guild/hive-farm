return function(test, eq, boot)
    local FULL = { 11, 12, 13, 14, 15, 16 }

    local function start(e, n, bosses, id)
        n.Tracker.StartRun(id or 209, id and "Stratholme" or "Zul'Farrak", e.state.now)
        n.Tracker.MarkRunActivity()
        for _, boss in ipairs(bosses or {}) do e.FireEvent("ENCOUNTER_END", boss, "Boss " .. boss, 1, 5, 1) end
    end
    local function run(e, n, sec, bosses, id)
        start(e, n, bosses, id)
        e.state.now = e.state.now + sec
        n.Tracker.FinishRun(e.state.now)
        return n.Tracker.GetRunHistory()[1]
    end
    local function relog(e)
        e.FireEvent("PLAYER_LOGOUT")
        return boot({ savedDB = e.HIVEFarmDB, now = e.state.now + 60 })
    end

    test("Routes: a run with two bosses never beats the full route", function()
        local e, n = boot()
        eq(run(e, n, 800, FULL).isNewPB, true)
        local short = run(e, n, 300, { 11, 12 })
        eq(short.isNewPB, false)
        eq(short.delta, nil)
        eq(short.pb, nil)
        eq(n.Tracker.HasPBFlash(), false)
        local status, killed, total = n.Routes.Status(short)
        eq(status, "short")
        eq(killed, 2)
        eq(total, 6)
        eq(#n.Tracker.GetBestRuns(), 1)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 800)
        eq(n.Tracker.GetBestRuns()[1].count, 1)
        local fast = run(e, n, 750, FULL)
        eq(fast.isNewPB, true)
        eq(fast.delta, -50)
    end)

    test("Routes: an extra rare counts, and an aborted first run steps aside for the full one", function()
        local e, n = boot()
        run(e, n, 200, { 11, 12 })
        eq(run(e, n, 800, FULL).isNewPB, true)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 800)
        run(e, n, 820, FULL)
        local rare = run(e, n, 700, { 11, 12, 13, 14, 15, 16, 99 })
        eq(rare.isNewPB, true)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 700)
        eq(n.Tracker.GetBestRuns()[1].bosses, 6)
    end)

    test("Routes: two aborted runs around the first full one do not become the route", function()
        local e, n = boot()
        n.db.bestRuns["209"] = { key = "209", name = "Zul'Farrak", bestSec = 758, count = 8, totalSec = 7248 }
        local want = { 758, 758, 758, 790, 790 }
        for i, r in ipairs({ { 300, { 11, 12 } }, { 830, FULL }, { 436, { 11, 12 } }, { 790, FULL }, { 310, { 11, 12 } } }) do
            run(e, n, r[1], r[2])
            eq(n.Tracker.GetBestRuns()[1].bestSec, want[i], i)
        end
        -- A rare that is up now and then must not become a duty.
        local f, m = boot()
        run(f, m, 830, { 11, 12, 13, 99 })
        for _ = 1, 2 do run(f, m, 800, { 11, 12, 13 }) end
        eq(m.Tracker.GetBestRuns()[1].bosses, 3)
    end)

    test("Routes: a wipe is no kill, both kill events count once and a reload keeps them", function()
        local e, n = boot()
        start(e, n, {})
        e.FireEvent("ENCOUNTER_END", 11, "Boss 11", 1, 5, 0)
        eq(n.Routes.Progress(n.db.run), 0)
        e.FireEvent("ENCOUNTER_END", 11, "Boss 11", 1, 5, 1)
        e.FireEvent("BOSS_KILL", 11, "Boss 11")
        e.FireEvent("BOSS_KILL", 12, "Boss 12")
        eq(n.Routes.Progress(n.db.run), 2)
        n.Tracker.FinishRun(e.state.now + 400)
        eq(n.db.bestRuns["209"].runs[1].bosses, "11,12")
        e.FireEvent("ENCOUNTER_END", 13, "Boss 13", 1, 5, 1)
        eq(n.db.run, nil)
    end)

    test("Routes: both halves of a dungeon keep their own best time", function()
        local e, n = boot()
        for _, sec in ipairs({ 900, 880 }) do run(e, n, sec, { 1, 2, 3 }, 329) end
        for _, sec in ipairs({ 700, 650 }) do run(e, n, sec, { 7, 8 }, 329) end
        local rows = n.Tracker.GetBestRuns()
        eq(#rows, 2)
        eq(rows[1].bestSec, 650)
        eq(rows[2].bestSec, 880)
        eq(n.Routes.Title(rows[1]), "Stratholme: Boss 8")
        eq(n.Routes.BossNames(rows[2]), "Boss 1, Boss 2, Boss 3")
        start(e, n, { 1 }, 329)
        eq(n.Tracker.GetRunState().pb, 880)
        n.db.run = nil
        start(e, n, { 7 }, 329)
        eq(n.Tracker.GetRunState().pb, 650)
        eq(select(3, n.Tracker.GetLiveRunClock()), 650)
        n.db.run = nil
        n.Tracker.ClearBestRun("329", rows[1])
        eq(#n.Tracker.GetBestRuns(), 1)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 880)
        n.Tracker.ClearBestRun("329", n.Tracker.GetBestRuns()[1])
        eq(#n.Tracker.GetBestRuns(), 0)
    end)

    test("Routes: an old best time stays until a full route replaces it", function()
        local e, n = boot()
        n.db.bestRuns["209"] = { key = "209", name = "Zul'Farrak", bestSec = 758, count = 8, totalSec = 7248 }
        eq(run(e, n, 300, { 11, 12 }).isNewPB, false)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 758)
        eq(run(e, n, 310, { 11, 12 }).isNewPB, false)
        eq(run(e, n, 820, FULL).isNewPB, false)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 758)
        eq(run(e, n, 800, FULL).isNewPB, false)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 800)
        local last = n.Tracker.GetRunHistory()[1]
        n.Tracker.ToggleRunSkipped(last)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 820)
        n.Tracker.ToggleRunSkipped(last)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 800)
    end)

    test("Routes: without boss reports a run under half the usual time is left out", function()
        local e, n = boot()
        for _, sec in ipairs({ 800, 820, 780, 810 }) do run(e, n, sec) end
        eq(run(e, n, 200).isNewPB, false)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 780)
        eq(run(e, n, 700).isNewPB, true)
        n.db.bestRuns["209"] = { key = "209", name = "Zul'Farrak", bestSec = 758, count = 8, totalSec = 7248 }
        eq(run(e, n, 205).isNewPB, false)
        eq(run(e, n, 740).delta, -18)
    end)

    test("Routes: taken out by hand, back again and still there after a login", function()
        local e, n = boot()
        run(e, n, 800, FULL)
        local fast = run(e, n, 600, FULL)
        eq(n.Tracker.ToggleRunSkipped(fast), true)
        eq(n.Routes.Status(fast), "skip")
        eq(fast.isNewPB, false)
        eq(n.Tracker.HasPBFlash(), false)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 800)
        local _, m = relog(e)
        eq(m.Tracker.GetBestRuns()[1].bestSec, 800)
        local again = m.Tracker.GetRunHistory()[1]
        eq(m.Tracker.ToggleRunSkipped(again), true)
        eq(again.isNewPB, true)
        eq(again.delta, -200)
        eq(m.Tracker.GetBestRuns()[1].bestSec, 600)
        eq(m.Tracker.ToggleRunSkipped({ key = "209", at = 1, duration = 5 }), false)
    end)

    test("Routes: the best time outlives the kept runs and a new habit becomes the route", function()
        local e, n = boot()
        run(e, n, 500, FULL)
        for _ = 1, 30 do run(e, n, 800, FULL) end
        local rec = n.db.bestRuns["209"]
        eq(#rec.runs, 20)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 500)
        eq(n.Tracker.GetBestRuns()[1].count, 31)
        for _ = 1, 7 do run(e, n, 300, { 11, 12, 13 }) end
        eq(n.Tracker.GetBestRuns()[1].bestSec, 300)
        eq(n.Tracker.GetBestRuns()[1].bosses, 3)
        for i = 1, 90 do run(e, n, 400, { i + 100 }) end
        local sets = 0
        eq(#n.Tracker.GetBestRuns(), 2)
        eq(n.Tracker.GetBestRuns()[2].bestSec, 500)
        for _ in pairs(rec.older) do sets = sets + 1 end
        assert(sets <= 40, sets)
    end)

    test("Routes: shared bosses keep separate times, counts, live clock and deletion", function()
        local e, n = boot()
        local pair = { 11, 12 }
        run(e, n, 830, FULL)
        eq(n.Tracker.GetBestRuns()[1].provisional, true)
        run(e, n, 800, FULL)
        local aborted = run(e, n, 100, pair)
        run(e, n, 310, pair)
        run(e, n, 320, { 12, 11 })
        eq(#n.Tracker.GetBestRuns(), 1)
        local short = run(e, n, 300, pair)
        eq(short.isNewPB, false)
        eq(short.delta, nil)
        eq(n.Routes.Status(aborted), "short")
        eq(n.Tracker.GetBestRuns()[1].count, 3)
        e, n = relog(e)
        start(e, n, pair)
        eq(n.Tracker.GetRunState().pb, 300)
        e.FireEvent("BOSS_KILL", 13, "Boss 13")
        eq(n.Tracker.GetRunState().pb, 800)
        n.db.run = nil
        eq(run(e, n, 780, FULL).delta, -20)
        eq(n.Tracker.GetBestRuns()[2].count, 3)
        n.Tracker.ClearBestRun("209", n.Tracker.GetBestRuns()[1])
        eq(#n.Tracker.GetBestRuns(), 1)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 780)
    end)

    test("Routes: a slower rare and bossless exits never replace the full time", function()
        local e, n = boot()
        run(e, n, 830, FULL)
        run(e, n, 890, { 11, 12, 13, 14, 15, 16, 99 })
        eq(n.Tracker.GetBestRuns()[1].bestSec, 830)
        eq(n.Tracker.GetBestRuns()[1].bosses, 6)
        for _, t in ipairs({ 120, 130, 140 }) do run(e, n, t) end
        local rows = n.Tracker.GetBestRuns()
        eq(#rows, 2)
        eq(rows[1].bestSec, 120)
        eq(rows[2].bestSec, 830)
        eq(rows[2].count, 2)
        start(e, n, {})
        eq(n.Tracker.GetRunState().pb, 830)
    end)

    test("Routes: three shortcuts leave even a provisional full time intact", function()
        local e, n = boot()
        run(e, n, 830, FULL)
        for _ = 1, 3 do run(e, n, 300, { 11, 12 }) end
        eq(#n.Tracker.GetBestRuns(), 2)
        eq(n.Tracker.GetBestRuns()[2].bestSec, 830)
        run(e, n, 800, FULL)
        eq(n.Tracker.GetBestRuns()[2].count, 2)
        eq(n.Tracker.GetBestRuns()[1].bestSec, 300)
    end)

    test("Routes: a confirmed shortcut cannot retire a legacy full time", function()
        local e, n = boot()
        n.db.bestRuns["209"] = { key = "209", bestSec = 758, count = 8, totalSec = 7248 }
        start(e, n, {})
        eq(n.Tracker.GetRunState().pb, 758)
        n.db.run = nil
        for _ = 1, 3 do run(e, n, 300, { 11, 12 }) end
        eq(n.Tracker.GetBestRuns()[2].bestSec, 758)
        run(e, n, 830, FULL)
        run(e, n, 810, FULL)
        eq(#n.Tracker.GetBestRuns(), 2)
        eq(n.Tracker.GetBestRuns()[2].bestSec, 810)
    end)

    test("Routes: two slow shortcuts cannot absorb a provisional full run", function()
        local e, n = boot()
        run(e, n, 830, FULL)
        for _, sec in ipairs({ 660, 665 }) do run(e, n, sec, { 11, 12 }) end
        local rows = n.Tracker.GetBestRuns()
        eq(#rows, 1)
        eq(rows[1].bestSec, 830)
        eq(rows[1].count, 1)
        run(e, n, 670, { 11, 12 })
        rows = n.Tracker.GetBestRuns()
        eq(#rows, 2)
        eq(rows[1].count, 3)
        eq(rows[2].bestSec, 830)
    end)

    test("Routes: clearing a shortcut leaves the old best intact", function()
        local e, n = boot()
        n.db.bestRuns["209"] = { key = "209", bestSec = 758, count = 8, totalSec = 7248 }
        for _ = 1, 3 do run(e, n, 300, { 11, 12 }) end
        n.Tracker.ClearBestRun("209", n.Tracker.GetBestRuns()[1])
        local rows = n.Tracker.GetBestRuns()
        eq(#rows, 1)
        eq(rows[1].bestSec, 758)
        eq(rows[1].count, 8)
    end)

    test("Routes: one click in the list takes a run out and says so", function()
        local e, n = boot()
        run(e, n, 800, FULL)
        run(e, n, 600, FULL)
        n.Window.Show("session")
        n.Window.SetRunsView("recent")
        local p
        for _, f in ipairs(e.state.frames) do if f.slotRows then p = f end end
        local row = p.pbRows[1]
        row._scripts.OnEnter(row)
        assert(table.concat(e.GameTooltip.lines, "\n"):find(n.L.RUN_SKIP, 1, true))
        row:Click()
        eq(n.Tracker.GetBestRuns()[1].bestSec, 800)
        local tip = table.concat(e.GameTooltip.lines, "\n")
        assert(tip:find(n.L.RUN_NOT_BEST, 1, true))
        assert(tip:find(n.L.RUN_UNSKIP, 1, true))
        row:Click()
        eq(n.Tracker.GetBestRuns()[1].bestSec, 600)
    end)
    test("Routes: bossless median survives folding behind twenty boss runs", function()
        local e, n = boot()
        for _ = 1, 3 do run(e, n, 800) end
        for _ = 1, 20 do run(e, n, 750, FULL) end
        eq(n.Routes.Status(run(e, n, 40)), "short")
        eq(n.Routes.Status(run(e, n, 400)), "best")
        eq(n.Routes.Rows(n.db.bestRuns["209"])[2].count, 4)
    end)

    test("Routes: reinstating the first run confirms its matching successor", function()
        local e, n = boot()
        local first = run(e, n, 790, FULL)
        n.Tracker.ToggleRunSkipped(first)
        local second = run(e, n, 800, FULL)
        n.Tracker.ToggleRunSkipped(first)
        local row = n.Tracker.GetBestRuns()[1]
        eq(row.bestSec, 790)
        eq(row.count, 2)
        eq(n.Routes.Status(second), "best")
        eq(n.Routes.Status(first), "best")
    end)

end
