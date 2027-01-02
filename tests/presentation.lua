return function(test, eq, boot)
    local function find(e, key)
        for _, frame in ipairs(e.state.frames) do
            if frame[key] then return frame end
        end
    end

    local function flushTimers(e)
        local i = 1
        while i <= #e.state.timers do
            local t = e.state.timers[i]
            if t.delay == 0 and not t.done then t.done = true; t.cb() end
            i = i + 1
        end
    end

    local function lockTime(hud)
        local clock, parts = hud.lockClock, {}
        assert(clock:IsVisible())
        for i, digit in ipairs(clock.digits) do parts[i] = digit:GetText() end
        return table.concat(parts)
    end

    test("Both languages can set the first goal from the micro bar or slash command without starting a session", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.HUD.SetShown(true)
            n.HUD.SetMode("micro")
            local f = find(e, "gphHit")
            f.gphHit._scripts.OnEnter(f.gphHit)
            assert(table.concat(e.GameTooltip.lines):find(n.L.TIP_GOAL_SET, 1, true))
            f.gphHit:Click()
            eq(f.goalEdit:IsShown(), true)
            f.goalEdit:SetText("80")
            f.goalEdit._scripts.OnEnterPressed(f.goalEdit)
            eq(n.db.hud.goldGoal, 80)
            n.db.session.goalAlerted = true
            n.HandleSlash("goal 150")
            eq(n.db.session.goalAlerted, false)
            eq(n.db.hud.goldGoal, 150)
            eq(f.goalTrack:IsShown(), true)
            for _, command in ipairs({ "goal", "goal -1", "goal 10.5", "goal abc", "goal 0 gold", "goal 100001" }) do
                n.HandleSlash(command)
                eq(n.db.hud.goldGoal, 150, command)
            end
            n.HandleSlash("GOAL 100000")
            eq(n.db.hud.goldGoal, 100000)
            n.HandleSlash("goal 0")
            eq(n.db.hud.goldGoal, 0)
            eq(f.goalTrack:IsShown(), false)
            e.state.combat = true
            e.FireEvent("PLAYER_REGEN_DISABLED")
            f.gphHit:Click()
            eq(f.goalEdit:IsShown(), false)
            eq(n.db.session.running, false)
            eq(n.db.session.startedAt, nil)
        end
    end)

    test("Opening Farm leaves movement keys alone and only the active editor can keep focus", function()
        local e, n = boot()
        n.Tour.Dismiss(true)
        n.SetGoldGoal(100)
        -- An edit box can already own the keyboard by the time SetAutoFocus runs.
        local create = e.CreateFrame
        e.CreateFrame = function(kind, ...)
            local f = create(kind, ...)
            if kind == "EditBox" and f:IsVisible() and f:IsAutoFocus() then f:SetFocus() end
            return f
        end
        n.HandleSlash("")
        local edit = e.HIVEFarmGoldGoalInput
        eq(e.state.focus, nil, "first open")
        eq(edit:IsAutoFocus(), false)
        eq(edit:GetText(), "100")
        edit:SetFocus()
        edit:SetText("120")
        edit._mouseOver = true
        e.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        n.Window.Refresh()
        eq(e.state.focus, edit)
        eq(edit:GetText(), "120")
        edit._mouseOver = false
        e.FireEvent("GLOBAL_MOUSE_DOWN", "RightButton")
        eq(e.state.focus, nil, "turn the camera")
        eq(edit._events.GLOBAL_MOUSE_DOWN, nil)
        eq(n.db.hud.goldGoal, 120)
        edit:SetFocus()
        edit:SetText("200")
        edit._scripts.OnEscapePressed(edit)
        eq(n.db.hud.goldGoal, 120)
        eq(e.state.focus, nil)
        for _, tab in ipairs({ "stats", "prices", "hud" }) do
            edit:SetFocus()
            n.Window.Show(tab)
            eq(e.state.focus, nil, tab)
            n.Window.Show("session")
            eq(e.state.focus, nil, "back to session")
        end
        edit:SetFocus()
        n.Window.Toggle()
        eq(e.state.focus, nil)
        n.Window.Toggle()
        eq(e.state.focus, nil)
        edit:SetFocus()
        edit:SetText("20")
        n.SetGoldGoal(150)
        eq(e.state.focus, nil)
        eq(edit:GetText(), "150", "new goal replaces an old draft")
        edit:SetFocus()
        edit:SetText("80")
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(e.state.focus, nil, "pull while typing")
        eq(n.db.hud.goldGoal, 150)
        eq(edit:GetText(), "150")
        n.Window.Show("stats")
        n.Window.Show("session")
        edit:SetFocus()
        eq(e.state.focus, nil, "no goal entry during combat")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        edit:SetFocus()
        eq(e.state.focus, edit)
        edit:SetText("350")
        edit._scripts.OnEnterPressed(edit)
        eq(e.state.focus, nil)
        eq(n.db.hud.goldGoal, 350)
        for _, mode in ipairs({ "compact", "micro" }) do
            n.HUD.SetMode(mode)
            local f = mode == "compact" and n.HUD.View.compact or find(e, "gphHit")
            local hit = f.goalRow or f.gphHit
            hit:Click()
            eq(e.state.focus, f.goalEdit)
            local target = n.db.hud.goldGoal + 50
            f.goalEdit:SetText(tostring(target))
            e.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
            eq(e.state.focus, nil)
            eq(f.goalEdit:IsShown(), false)
            eq(n.db.hud.goldGoal, target, mode .. " saves on outside click like the session tab")
            eq(edit:GetText(), tostring(target))
            hit:Click()
            f.goalEdit:SetText("999")
            f.goalEdit._scripts.OnEscapePressed(f.goalEdit)
            eq(n.db.hud.goldGoal, target)
            eq(e.state.focus, nil)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("The HUD click that saves a goal cannot reopen the editor on release", function()
        local e, n = boot()
        n.Tour.Dismiss(true)
        n.HUD.SetShown(true)
        n.SetGoldGoal(100)
        for _, mode in ipairs({ "compact", "micro" }) do
            n.HUD.SetMode(mode)
            local f = mode == "compact" and n.HUD.View.compact or find(e, "gphHit")
            local hit = f.goalRow or f.gphHit
            for _, release in ipairs({ "click", "up", "drag" }) do
                hit._mouseOver = true
                hit:Click()
                eq(e.state.focus, f.goalEdit)
                local goal = n.db.hud.goldGoal + 50
                f.goalEdit:SetText(tostring(goal))
                local start = #e.state.timers
                e.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
                eq(n.db.hud.goldGoal, goal)
                eq(e.state.focus, nil)
                if release == "click" then hit:Click() end
                if release == "drag" then hit._mouseOver = false end
                e.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
                if release == "up" then hit:Click() end
                eq(e.state.focus, nil, mode .. " reopened on release")
                eq(f.goalEdit._events.GLOBAL_MOUSE_UP, nil)
                for i = start + 1, #e.state.timers do
                    local t = e.state.timers[i]
                    if t.delay == 0 then t.cb() end
                end
            end
            hit._mouseOver = true
            hit:Click()
            eq(e.state.focus, f.goalEdit, "the next click still opens the editor")
            f.goalEdit._scripts.OnEscapePressed(f.goalEdit)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("A pull frees the keyboard before lockdown and never saves an unfinished goal", function()
        for _, editor in ipairs({ "session", "compact", "micro" }) do
            local e, n = boot()
            n.Tour.Dismiss(true)
            n.SetGoldGoal(100)
            n.HUD.SetShown(editor ~= "session")
            n.Window.Show("session")
            local goal = e.HIVEFarmGoldGoalInput
            if editor == "session" then
                goal:SetFocus()
            else
                n.HUD.SetMode(editor)
                local f = editor == "compact" and n.HUD.View.compact or find(e, "gphHit")
                local hit = f.goalRow or f.gphHit
                hit:Click()
            end
            local edit = assert(e.state.focus)
            edit:SetText("250")
            e.FireEvent("PLAYER_REGEN_DISABLED")
            eq(e.state.focus, nil, editor)
            eq(goal:IsEnabled(), false)
            eq(edit._events.GLOBAL_MOUSE_DOWN, nil)
            eq(goal:GetText(), "100")
            eq(n.db.hud.goldGoal, 100)
            e.state.combat = true
            n.Window.Refresh(true)
            goal:SetFocus()
            eq(e.state.focus, nil)
            e.state.combat = false
            e.FireEvent("PLAYER_REGEN_ENABLED")
            eq(goal:IsEnabled(), true)
            eq(n.db.hud.goldGoal, 100)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Switching the tour preview leaves the choices and actions in place", function()
        local e, n = boot()
        local t = e.HIVEFarmTour
        local height, stage = t:GetHeight(), t.demo:GetHeight()
        for _, mode in ipairs({ "micro", "compact", "micro" }) do
            n.Tour.SelectMode(mode)
            eq(t:GetHeight(), height)
            eq(t.demo:GetHeight(), stage)
            eq(n.db.session.running, false)
            eq(n.db.hud.mode, "compact")
        end
    end)

    test("Tour playback, new and sorting only change the example in either layout", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            for _, mode in ipairs({ "compact", "micro" }) do
                local e, n = boot({ locale = locale })
                local t = e.HIVEFarmTour
                local session, sort, height = n.db.session, n.db.hud.lootSort, t:GetHeight()
                local tile = t.demoCompact
                eq(tile.example:IsVisible(), true)
                tile.sortBtn:Click()
                eq(tile.sortBtn.latest, true)
                eq(n.db.hud.lootSort, sort)
                tile.newBtn:Click()
                eq(tile.ready:IsVisible(), true)
                n.Tour.SelectMode(mode)
                local demo = t.active
                eq(demo.ready:IsVisible(), true)
                demo.playBtn:Click()
                eq(demo.example:IsVisible(), true)
                demo.playBtn:Click()
                eq(demo.example:IsVisible(), true)
                n.Tour.SelectMode("compact")
                eq(tile.time:GetText(), n.L.PAUSED)
                eq(tile.stateLine._vertexColor[1], n.UI.COLOR.amber[1])
                eq(tile.playBtn.label:GetText(), n.L.BTN_RESUME)
                tile.playBtn:Click()
                eq(tile.time:GetText(), "00:30:00")
                eq(tile.stateLine._vertexColor[1], n.UI.COLOR.ok[1])
                eq(t:GetHeight(), height)
                eq(n.db.session, session)
                eq(session.startedAt, nil)
                eq(n.db.hud.shown, false)
                eq(n.db.hud.mode, "compact")
                eq(#n.db.lockouts, 0)
                n.Tour.SelectMode(mode)
                t.showHudBtn:Click()
                eq(n.db.hud.mode, mode)
                eq(n.db.hud.shown, true)
                eq(n.db.hud.autoStart, false)
                eq(session.startedAt, nil)
                n.Tour.Show()
                eq(t.showHudBtn._style, "go")
                eq(t.startBtn, nil)
                eq(t.laterBtn, nil)
                t.active.playBtn:Click()
                eq(session.running, false)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("HUD controls follow the layout without overwriting hidden choices", function()
        local e, n = boot()
        local cfg = n.db.hud
        cfg.scale, cfg.lootSort, cfg.dropAlertGold = 0.7, "latest", 50
        n.Window.Show("hud")
        local p = find(e, "scaleSl")
        cfg.mode, cfg.dropAlert, cfg.frameless = "micro", false, true
        p:Refresh()
        eq(p.sortRow, nil)
        eq(p.alphaSl:IsShown(), false)
        eq(p.tLoot:IsShown(), false)
        eq(p.partToggles[2]:IsShown(), false)
        eq(p.dropRow:IsShown(), false)
        eq(p.moreBox:IsShown(), false)
        p.moreBtn:Click()
        eq(p.moreBox:IsShown(), true)
        cfg.mode, cfg.showLootTicker, cfg.dropAlert = "compact", false, true
        p:Refresh()
        eq(p.dropRow:IsShown(), true)
        eq(p.tLoot:IsShown(), true)
        eq(p.partToggles[2]:IsShown(), true)
        eq(cfg.lootSort, "latest")
        eq(cfg.scale, 0.7)
        eq(cfg.dropAlertGold, 50)
        n.Window.Show("prices")
        local prices = find(e, "advBtn")
        eq(prices.missingBtn, nil)
        eq(prices.advBox:IsShown(), false)
        prices.advBtn:Click()
        eq(prices.advBox:IsShown(), true)
        prices.advBtn:Click()
        eq(prices.advBox:IsShown(), false)
    end)

    test("HUD sliders step, reset independently and ignore unchanged or hidden input", function()
        for _, locale in ipairs({ "enUS", "deDE", "koKR" }) do
            local e, n = boot({ locale = locale })
            n.Window.Show("hud")
            local p, cfg = find(e, "scaleSl"), n.db.hud
            local scale, alpha = p.scaleSl, p.alphaSl
            local function wheel(c, d) c._scripts.OnMouseWheel(c, d) end
            local count = 0
            n.On("HUD_CHANGED", function() count = count + 1 end)
            eq(scale.resetIcon:IsShown(), false)
            scale.reset:Click()
            for _ = 1, 100 do scale.slider._scripts.OnValueChanged(scale.slider, 99.99999) end
            eq(count, 0)
            eq(scale.slider._mouseWheel, true)
            wheel(scale.slider, -1)
            wheel(scale.reset, -1)
            eq(count, 2)
            eq(cfg.scale, 0.90)
            eq(scale.value:GetText(), "90%")
            eq(scale.resetIcon:IsShown(), true)
            scale.slider:SetValue(85)
            eq(scale.value:GetText(), n.L.SCALE_SMALL:format(85))
            scale.reset._scripts.OnEnter(scale.reset)
            eq(e.GameTooltip.lines[3], n.L.TIP_KEY_LCLICK .. " " .. n.L.SLIDER_RESET:format(100))
            scale.reset._scripts.OnLeave(scale.reset)
            eq(e.GameTooltip:IsOwned(scale.reset), false)
            for _ = 1, 20 do wheel(scale.slider, -1) end
            eq(cfg.scale, 0.70)
            eq(count, 6)
            for _ = 1, 25 do wheel(scale.slider, 1) end
            eq(cfg.scale, 1.50)
            eq(count, 22)
            cfg.bgAlpha = 0.83
            p:Refresh()
            eq(alpha.value:GetText(), "83%")
            wheel(alpha.reset, 1)
            eq(cfg.bgAlpha, 0.85)
            scale.reset:Click()
            eq(cfg.scale, 1)
            eq(scale.resetIcon:IsShown(), false)
            eq(cfg.bgAlpha, 0.85)
            alpha.reset._scripts.OnEnter(alpha.reset)
            p.tFrame:Click()
            eq(e.GameTooltip:IsOwned(alpha.reset), false)
            eq(alpha.slider._mouseWheel, false)
            wheel(alpha.slider, 1)
            alpha.reset:Click()
            eq(cfg.bgAlpha, 0.85)
            p.tFrame:Click()
            eq(alpha.value:GetText(), "85%")
            alpha.reset:Click()
            eq(cfg.bgAlpha, 0.90)
            n.Window.Show("stats")
            wheel(scale.slider, -1)
            eq(cfg.scale, 1)
            eq(next(n.Diagnostics), nil)
        end
    end)

    local function visit(e, id, name)
        e.state.inInstance = id ~= nil
        e.state.instanceType = id and "party" or "none"
        e.state.instanceID, e.state.instanceName = id or 0, name or ""
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
    end

    test("The first compact timer, lockouts and goal inherit combat click-through and floating text", function()
        local e, n = boot()
        n.db.hud.frameless = true
        n.HUD.SetShown(true)
        local tile = n.HUD.View.compact
        eq(tile.goalEdit, nil)
        eq(tile.goalIco, nil)
        eq(tile.runTime, nil)
        eq(tile.resetBtn, nil)
        eq(tile.lootSortBtn, nil)
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        visit(e, 209, "Zul'Farrak")
        n.SetGoldGoal(100)
        assert(tile.goalRow:IsVisible() and tile.runBlock:IsVisible() and tile.lockBlock:IsVisible())
        assert(tile.lockTipHit and tile.resetBtn)
        for _, hit in ipairs({ tile.lockTipHit, tile.resetBtn, tile.goalRow, tile.runBlock }) do
            eq(hit:IsMouseMotionEnabled(), true)
            eq(hit:IsMouseClickEnabled(), false)
        end
        eq(tile.resetBtn._disabled, true)
        tile.resetBtn:Click()
        eq(e.state.resetCalls, 0)
        tile.goalRow:Click()
        eq(tile.goalEdit, nil)
        eq(tile.goalTxt._shadow[1], 1)
        eq(tile.runTime._shadow[1], 1)
        eq(tile.lockCountFs._shadow[1], 1)
        assert(tile.goalIco._farmShade:IsVisible())
        eq(#e.state.secureClicks, 0)
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(tile.lockTipHit:IsMouseClickEnabled(), true)
        n.db.hud.frameless = false
        n.HUD.Refresh()
        eq(tile.goalTxt._shadow[1], 0)
        eq(tile.runTime._shadow[1], 0)
        eq(tile.lockCountFs._shadow[1], 0)
        eq(tile.goalIco._farmShade:IsVisible(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("HUD goal editors are reused and cannot commit after hiding or changing goals elsewhere", function()
        local e, n = boot()
        n.SetGoldGoal(100)
        n.HUD.SetShown(true)
        for _, mode in ipairs({ "compact", "micro" }) do
            n.HUD.SetMode(mode)
            local f = mode == "compact" and n.HUD.View.compact or find(e, "gphHit")
            local hit = f.goalRow or f.gphHit
            eq(f.goalEdit, nil)
            for _, change in ipairs({ "hide", "mode", "other" }) do
                hit:Click()
                local edit = f.goalEdit
                assert(edit:IsVisible() and edit:HasFocus())
                edit:SetText("999")
                if change == "hide" then n.HUD.SetShown(false)
                elseif change == "mode" then n.HUD.SwapMode()
                else n.SetGoldGoal(200) end
                eq(edit:HasFocus(), false)
                eq(edit:IsShown(), false)
                edit._scripts.OnEnterPressed(edit)
                eq(n.db.hud.goldGoal, change == "other" and 200 or 100)
                n.HUD.SetShown(true)
                n.HUD.SetMode(mode)
                hit:Click()
                eq(f.goalEdit, edit)
                eq(edit:GetText(), tostring(n.db.hud.goldGoal))
                edit._scripts.OnEscapePressed(edit)
                n.SetGoldGoal(100)
            end
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("The idle reset buttons follow changes of party leader without repainting every roster update", function()
        for _, mode in ipairs({ "micro", "compact" }) do
            local e, n = boot()
            n.db.hud.lockoutDisplay = "always"
            n.HUD.SetShown(true)
            n.HUD.SetMode(mode)
            n.Window.Show("session")
            local hud = mode == "compact" and n.HUD.View.compact or find(e, "gphHit")
            local page = find(e, "slotRows")
            local changes = 0
            n.On("LOCKOUTS_CHANGED", function() changes = changes + 1 end)
            local function check(group, lead, event, expected)
                e.state.inGroup, e.state.isLeader = group, lead
                e.FireEvent(event)
                eq(page.resetBtn._disabled, group and not lead, "menu")
                eq(hud.resetBtn._disabled, group and not lead, mode)
                eq(changes, expected, event)
            end
            check(true, false, "GROUP_ROSTER_UPDATE", 1)
            check(true, false, "GROUP_ROSTER_UPDATE", 1)
            check(true, true, "PARTY_LEADER_CHANGED", 2)
            check(true, true, "GROUP_ROSTER_UPDATE", 2)
            check(true, false, "PARTY_LEADER_CHANGED", 3)
            check(false, false, "GROUP_ROSTER_UPDATE", 4)
        end
    end)

    local function run(e, gold, duration, id, name)
        name = name or "Maraudon"
        e.FireEvent("CHAT_MSG_SYSTEM", name .. " has been reset.")
        visit(e, id or 349, name)
        e.FireEvent("LOOT_OPENED", true, false)
        e.state.now = e.state.now + (duration or 240)
        if gold > 0 then e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. gold .. " Gold.") end
        visit(e)
    end

    test("Typical run resists outliers and retains a bounded window per instance including genuine zeroes", function()
        local e, n = boot()
        local review = n.RunReview
        n.Tracker.StartSession()
        run(e, 0)
        run(e, 2)
        eq(review.Typical("349").n, 2)
        eq(review.Typical("349").typical, nil)
        run(e, 90)
        eq(review.Typical("349").typical, 20000)
        eq(review.Typical("349").low, 0)
        run(e, 4)
        eq(review.Typical("349").typical, 30000)
        run(e, 3)
        eq(review.Typical("349").typical, 30000)
        run(e, 6)
        local row = review.Typical("349")
        eq(row.n, 5)
        eq(row.typical, 40000)
        eq(row.low, 20000)
        eq(row.high, 900000)
        for _ = 1, 21 do run(e, 15, 750, 429, "Dire Maul") end
        eq(#n.Tracker.GetRunHistory(), 20)
        eq(row, review.Typical("349"), "an unrelated dungeon does not invalidate this cached result")
        e.FireEvent("PLAYER_LOGOUT")
        local _, alt = boot({ savedDB = n.db, now = e.state.now + 3 })
        eq(alt.RunReview.Typical("349").typical, 40000)
        eq(alt.RunReview.Typical("429").typical, 150000)
        alt.Tracker.RemoveLifetimeZone("inst:349")
        eq(alt.RunReview.Typical("349"), nil)
        eq(alt.RunReview.Typical("429").typical, 150000)
        alt.Tracker.ResetLifetime()
        eq(alt.RunReview.Typical("429"), nil)
    end)

    test("The spot tooltip waits for a minute before projecting the five-run limit", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            for _, sec in ipairs({40, 60}) do
                local e, n = boot({ locale = locale })
                n.Tracker.StartSession()
                visit(e, 349, "Maraudon")
                e.FireEvent("CHAT_MSG_MONEY", locale == "deDE" and "Ihr plündert 10 Gold." or "You loot 10 Gold.")
                e.state.now = e.state.now + sec
                visit(e)
                n.Window.Show("stats")
                local row = find(e, "clearBtn").rows[1]
                row._scripts.OnEnter(row)
                eq(table.concat(e.GameTooltip.lines, " "):find("/h", 1, true) ~= nil, sec >= 60)
            end
        end
    end)

    test("Stats tooltip stays compact while route comparison keeps the median sample and late corrections", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.Tracker.StartSession()
            run(e, 0)
            run(e, 0)
            local z = n.db.lifetime.zones["inst:349"]
            n.Window.Show("stats")
            local row = find(e, "clearBtn").rows[1]
            local function tooltip()
                row._scripts.OnEnter(row)
                return table.concat(e.GameTooltip.lines, "\n")
            end
            assert(not tooltip():find(n.L.RUN_NEWEST_FIRST, 1, true))
            for i = 1, 4 do n.RunReview.Record(z, e.state.now + i, i * 10000, i * 10000) end
            assert(not tooltip():find(n.L.RUN_NEWEST_FIRST, 1, true), "spot tooltip stays compact")
            assert(tooltip():find(locale == "deDE" and "Ø " or "Avg ", 1, true), "localized average label")
            n.RunReview.Amend(z, { at = e.state.now + 3, copper = 55000, confirmed = 30000 })
            e.GameTooltip:ClearLines()
            n.RunReview.AddTypical(e.GameTooltip, "349", true)
            assert(table.concat(e.GameTooltip.lines, "\n"):find("4g 00s · 5g 50s* · 2g 00s · 1g 00s · 0g", 1, true))
            e.GameTooltip:ClearLines()
            n.RunReview.AddTypical(e.GameTooltip, "349")
            assert(not table.concat(e.GameTooltip.lines):find(n.L.RUN_NEWEST_FIRST, 1, true))
        end
    end)

    test("Delayed results preserve chronological ordering and separate safe and estimated median", function()
        local _, n = boot()
        local z = {}
        n.db.lifetime.zones["inst:70"] = z
        for _, at in ipairs({ 11, 12, 14, 15, 16, 13, 9 }) do n.RunReview.Record(z, at, at * 10000, at * 100) end
        local row = n.RunReview.Typical("70")
        eq(row.typical, 140000)
        eq(row.confirmed, 1400)
        eq(row.n, 5)
        eq(row.low, 120000)
        eq(row.high, 160000)
        eq(n.RunReview.Amount({ measured = false, copper = 0 }), "–")
        eq(n.RunReview.Amount({ measured = true, copper = 0 }), "0g")
        eq(n.RunReview.Amount({ measured = true, copper = 5000, confirmed = 0 }), "50s*")
        eq(n.RunReview.Amount({ measured = true, copper = 5000, pendingCount = 1 }), n.L.PRICE_PENDING)
    end)

    test("Recap shares the timer row and ends at 60 seconds, on fresh entry or on New", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        local compact = find(e, "runBlock")
        run(e, 8, 320)
        eq(compact.runZone:GetText(), n.L.RUN_LAST)
        run(e, 12)
        eq(n.RunReview.Latest().name, "Maraudon")
        eq(compact.runTime:GetText(), "04:00")
        eq(compact.runDelta:GetText(), "12g 00s")
        compact.runBlock._scripts.OnEnter(compact.runBlock)
        assert(table.concat(e.GameTooltip.lines):find(n.L.RUN_TIP_VALUE, 1, true))
        n.HUD.SetMode("micro")
        local micro = find(e, "runFs")
        eq(micro.runFs:GetText(), "04:00 · 12g 00s")
        eq(micro.runIco._farmGlyph, "trophy")
        eq(micro.bestLine:IsShown(), true)
        n.HUD.SetMode("compact")
        eq(compact.runZone:GetText(), n.L.NEW_PB, "leave out the split when the label would run into the value")
        compact.runZone.GetUnboundedStringWidth = function(fs) return #fs:GetText() * 6 end
        n.HUD.Refresh()
        eq(compact.runZone:GetText(), n.L.NEW_PB .. "  -1:20")
        eq(compact.runIco._farmGlyph, "trophy")
        eq(compact.bestLine:IsShown(), true)
        local glow = compact.bestLine._reflection
        glow:Finish()
        n.HUD.Refresh()
        eq(glow:IsPlaying(), false)
        n.db.hud.frameless = true
        n.HUD.Refresh()
        eq(compact.bestLine:IsShown(), false)
        n.db.hud.frameless = false
        n.HUD.Refresh()
        eq(glow:IsPlaying(), false)
        e.state.now = e.state.now + 59
        n.HUD.Refresh()
        eq(compact.runZone:GetText(), n.L.RUN_LAST)
        eq(compact.bestLine:IsShown(), false)
        n.HUD.SetMode("micro")
        assert(n.RunReview.Latest())
        eq(micro.runFs:GetText(), "04:00 · 12g 00s")
        eq(micro.bestLine:IsShown(), false)
        e.state.now = e.state.now + 1
        eq(n.RunReview.Latest(), nil)
        n.HUD.Refresh()
        eq(micro.runHit:IsShown(), false)
        run(e, 10)
        assert(n.RunReview.Latest())
        visit(e, 349, "Maraudon")
        eq(n.RunReview.Latest(), nil)
        eq(micro.runFs:GetText(), "04:00")
        e.FireEvent("LOOT_OPENED", true, false)
        e.state.now = e.state.now + 190
        visit(e)
        eq(n.RunReview.Latest().duration, 430, "the recap covers both legs")
        eq(n.RunReview.Typical("349").n, 3)
        run(e, 8)
        assert(n.RunReview.Latest())
        n.Tracker.ResetSession(false)
        eq(n.RunReview.Latest(), nil)
    end)

    test("Session views, net losses, estimates and pricing gaps agree in English and German", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.db.hud.showSplit = true
            n.HUD.SetShown(true)
            n.Tracker.StartSession()
            local l = "|cff1eff00|Hitem:12364::::::::60:::::::|h[Emerald]|h|r"
            e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100000 end } } }
            n.Tracker.AddLootedItem(l, 12364, 1)
            flushTimers(e)
            n.Window.Show("session")
            local session = find(e, "slotRows")
            local hud = find(e, "runBlock")
            eq(hud.totalLbl:GetText(), n.L.PRICE_PENDING)
            eq(session.lootRows[1].val:GetText(), "–")
            e.state.items[12364] = { link = l, name = "Emerald", sellPrice = 8000, quality = 2 }
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 12364, true)
            e.FireEvent("CHAT_MSG_MONEY", locale == "deDE" and "Ihr plündert 2 Gold." or "You loot 2 Gold.")
            flushTimers(e)
            e.state.now = e.state.now + 600
            n.Tracker.AddRepairCost(130000)
            eq(hud.totalVal:GetText(), "-1g 50s*")
            n.db.hud.goldGoal = 50
            n.Emit("HUD_CHANGED")
            eq(hud.goalTxt:GetText(), "50g", "the value above is not said twice")
            n.db.hud.goldGoal = 25000
            n.Emit("HUD_CHANGED")
            eq(hud.goalTxt:GetText(), n.FormatGold(250000000, true), "grouped like every other amount")
            hud.goalRow._scripts.OnEnter(hud.goalRow)
            local goalLines = table.concat(e.GameTooltip.lines, "\n")
            assert(goalLines:find(n.L.GOLD_GOAL_LABEL, 1, true), "goal row shows dedicated goal tooltip")
            assert(goalLines:find("-1g 50s*", 1, true), goalLines)
            hud.gphBlock._scripts.OnEnter(hud.gphBlock)
            local lines = table.concat(e.GameTooltip.lines, "\n")
            assert(lines:find(n.L.STATS_CONFIRMED, 1, true), "the tooltip names the safe part")
            assert(lines:find("-1g 50s*", 1, true), lines)
            assert(lines:find("-1g 50s 00c*", 1, true),
                "the net row carries the star like the goal row: " .. lines)
            local said
            local origPrint = n.Print
            n.Print = function(text) said = text end
            e.SlashCmdList.HIVEFARM("goal 25000")
            n.Print = origPrint
            assert(said:find(hud.goalTxt:GetText(), 1, true), "chat and tile name the goal alike")
            n.db.hud.goldGoal = 50
            n.db.hud.showSessionTotal = false
            n.Emit("HUD_CHANGED")
            eq(hud.goalTxt:GetText() .. " " .. hud.goalTargetFs:GetText(), "-1g 50s* / 50g")
            n.db.hud.showSessionTotal, n.db.hud.goldGoal = true, 0
            n.Emit("HUD_CHANGED")
            eq(hud.gph:GetText(), "-9g 00s")
            eq(hud.gph._textColor[1], n.UI.COLOR.emberRim[1])
            eq(hud.gphUnit:GetText(), "/h*")
            eq(hud.splitLbl1:GetText(), n.L.STATS_SORT_SAFE)
            eq(hud.splitVal1:GetText(), "-11g 00s", "2g safe less 13g repairs")
            eq(hud.splitVal2:GetText(), "9g 50s")
            eq(session.kpis[2]:GetText(), "-1g 50s*")
            eq(session.kpis[3]:GetText(), "2g 00s")
            n.HandleSlash("stats")
            local stats = find(e, "colHeads")
            eq(stats.kpis[1]:GetText(), "-1g 50s")
            eq(stats.kpis[2].sub:GetText(), n.L.STATS_SHARE_SUB:format(17))
            eq(stats.kpis[3].sub:GetText(), n.L.STATS_SHARE_SUB:format(83))
            eq(stats.kpis[4].sub:GetText(), n.L.STATS_AVG_NET:format("-9g 00s"))
            stats.spotBasis:Click()
            eq(stats.rows[1].val:GetText(), "2g 00s", "safe-only sort uses safe total")
            n.db.prices.deductRepairs = false
            n.Emit("TRACKER_UPDATED")
            eq(hud.totalVal:GetText(), "11g 50s*")
            hud.gphBlock._scripts.OnEnter(hud.gphBlock)
            assert(not table.concat(e.GameTooltip.lines):find(n.L.REPAIRS, 1, true))
        end
    end)

    test("Window builds pages on demand, HUD toggle works and slash commands require explicit clicks", function()
        local e, n = boot()
        eq(e.HIVEFarmWindow, nil)
        n.HandleSlash("pause")
        n.HandleSlash("stop")
        eq(n.db.session.running, false)
        n.HandleSlash("stats")
        eq(find(e, "slotRows"), nil)
        eq(find(e, "srcRows"), nil)
        eq(find(e, "tShow"), nil)
        assert(find(e, "colHeads"):IsShown())
        n.Window.SelectTab("hud")
        local toggle = find(e, "tShow").tShow
        toggle:Click()
        eq(n.db.hud.shown, true)
        toggle:Click()
        eq(n.db.hud.shown, false)
        n.HandleSlash("start")
        n.HandleSlash("pause")
        n.HandleSlash("pause")
        eq(n.db.session.running, false)
        n.HandleSlash("start")
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 7 Gold.")
        n.HandleSlash("reset")
        eq(e.state.resetCalls, 0)
        local session = find(e, "slotRows")
        assert(session:IsVisible())
        n.HandleSlash("new")
        n.HandleSlash("clear")
        eq(n.Tracker.GetStats().gross, 70000)
        eq(session.newBtn.label:GetText(), n.L.BTN_CONFIRM)
        session.newBtn:Click()
        eq(n.db.session.running, false)
        eq(n.Tracker.GetStats().gross, 0)
        eq(n.Tracker.GetLifetimeStats().total, 70000)
    end)

    test("Confirmations expire and stay with the visible record and session", function()
        local e, n = boot()
        n.Tracker.StartSession()
        run(e, 7)
        run(e, 8, 320, 429, "Dire Maul")
        n.Window.Show("session")
        local p = find(e, "slotRows")
        n.Window.SetRunsView("best")
        local first, second = p.pbRows[1], p.pbRows[2]
        first.del:Click()
        eq(first.best:GetText(), n.L.BTN_CONFIRM)
        second.del:Click()
        eq(#n.Tracker.GetBestRuns(), 2)
        eq(second.best:GetText(), n.L.BTN_CONFIRM)
        e.state.now = e.state.now + 5
        second.del:Click()
        eq(#n.Tracker.GetBestRuns(), 2)
        n.Window.Show("prices")
        n.Window.Show("session")
        second.del:Click()
        eq(#n.Tracker.GetBestRuns(), 2)
        second.del:Click()
        eq(#n.Tracker.GetBestRuns(), 1)
        eq(n.Tracker.GetBestRuns()[1].key, "349")
        eq(#n.Tracker.GetRunHistory(), 2)
        n.HandleSlash("new")
        n.Window.Toggle()
        n.Window.Show("session")
        p.newBtn:Click()
        eq(n.Tracker.GetStats().gross, 150000)
        n.Window.Show("hud")
        n.Window.Show("session")
        p.newBtn:Click()
        eq(n.Tracker.GetStats().gross, 150000)
        p.newBtn:Click()
        eq(n.Tracker.GetStats().gross, 0)
    end)

    test("Compact and window prompts stay legible without restyling the live breakdown", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local function hint(fs, size, shadow, color)
                eq(fs._font[1], n.Media.FONT_STRONG)
                eq(fs._font[2], size)
                eq(fs._font[3], "")
                eq(fs._roundLayout, true)
                eq(fs._shadow[1], shadow)
                eq(fs._shadow[2], -shadow)
                if color then
                    for i = 1, 3 do eq(fs._textColor[i], color[i]) end
                end
            end
            local cfg, c = n.db.hud, n.UI.COLOR
            cfg.showLootTicker, cfg.showSplit = true, true
            n.HUD.SetShown(true)
            local tile = find(e, "runBlock")
            for _, scale in ipairs({ 0.70, 0.85, 1, 1.25, 1.50 }) do
                cfg.scale = scale
                for _, floating in ipairs({ true, false }) do
                    cfg.frameless = floating
                    n.HUD.Refresh()
                    hint(tile.readyHint, 14, floating and 1 or 0, false)
                    eq(tile.readyHint:IsShown(), false, "Start needs no sentence beside it")
                    eq(tile.lootBlock:IsShown(), false, "Ready state hides empty loot block")
                    eq(tile.splitLbl1:IsShown(), false)
                    eq(tile.splitVal2:IsShown(), false)
                end
            end
            cfg.showSplit = false
            n.HUD.Refresh()
            eq(tile.readyHint:IsShown(), false)
            eq(tile.splitLbl1:IsShown(), false)
            cfg.showSplit = true
            n.HUD.Refresh()
            eq(tile.readyHint:IsShown(), false)
            n.Window.Show("session")
            local session = find(e, "slotRows")
            hint(session.lootEmpty, 14, 0, c.text2)
            hint(session.visitsEmpty, 13, 0, c.text3)
            hint(session.pbEmpty, 13, 0, c.text3)
            n.Window.Show("stats")
            hint(find(e, "colHeads").empty, 14, 0, c.text2)
            n.Tracker.StartSession()
            eq(tile.readyHint:IsShown(), false)
            eq(tile.splitLbl1:IsShown(), true)
            eq(tile.splitLbl1._font[1], n.Media.FONT_STRONG)
            eq(tile.splitLbl1._font[2], 13)
            eq(tile.splitLbl1._roundLayout, true)
            eq(tile.splitVal1._roundLayout, true)
            eq(tile.splitDot._roundLayout, true)
            eq(tile.splitLbl2._font[1], n.Media.FONT_STRONG)
            eq(tile.splitLbl2._font[2], 13)
            eq(tile.splitLbl2._roundLayout, true)
            eq(tile.splitVal2._roundLayout, true)
            eq(tile.totalLbl._font[1], n.Media.FONT_STRONG)
            eq(tile.totalLbl._font[2], 13)
            eq(tile.totalLbl._roundLayout, true)
            n.Tracker.ResetSession(false)
            eq(tile.readyHint:IsShown(), false)
            eq(tile.splitLbl1:IsShown(), false)
        end
    end)

    test("A fresh session can start at the dungeon's door, a pause by hand stays one", function()
        local e, n = boot()
        visit(e, 209, "Zul'Farrak")
        eq(n.db.session.running, false, "off unless the player wants it")
        eq(n.db.session.startedAt, nil)

        for _, reentry in ipairs({ false, true }) do
            e, n = boot()
            if reentry then
                visit(e, 209, "Zul'Farrak")
                visit(e)
            end
            n.db.hud.autoStart = true
            eq(n.db.session.running, false, "the switch alone starts nothing")
            visit(e, 209, "Zul'Farrak")
            eq(n.db.session.running, true)
            eq(n.db.session.activeZoneKey, "inst:209")
            eq(n.db.run.sessionPaused, false)
            eq(n.db.run.measured, true, "measured from its start")
            e.state.now = e.state.now + 30
            eq(n.Tracker.GetStats().elapsed, 30)
        end

        n.Tracker.PauseSession()
        visit(e)
        visit(e, 349, "Maraudon")
        eq(n.db.session.running, false, "paused by hand")
        n.Tracker.NewSession()
        eq(n.db.session.running, true, "New inside a dungeon starts right away with the switch on")
        visit(e)
        n.Tracker.NewSession()
        eq(n.db.session.running, false, "nothing starts in the open world")
        visit(e, 209, "Zul'Farrak")
        eq(n.db.session.running, true)

        -- Ready inside, then death: the way back in is an entrance too, the run keeps its clock.
        n.Tracker.ResetSession(false)
        eq(n.db.session.running, false)
        e.state.now = e.state.now + 60
        e.state.deadOrGhost = true
        visit(e)
        eq(n.db.run.corpsePaused, true)
        e.state.deadOrGhost = false
        visit(e, 209, "Zul'Farrak")
        eq(n.db.run.corpsePaused, false)
        eq(n.db.session.running, true)
        eq(n.db.run.sessionPaused, false)
    end)

    test("A running instance clock explains when loot starts, with matching pause and resume actions", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.HUD.SetShown(true)
            n.db.hud.showSplit = true
            local tile = find(e, "runBlock")
            visit(e, 209, "Zul'Farrak")
            eq(tile.readyHint:IsShown(), true)
            eq(tile.readyHint:GetText(), n.L.HUD_RUN_READY_HINT)
            eq(tile.readyHint._textColor[1], n.UI.COLOR.amber[1])
            eq(tile.splitLbl1:IsShown(), false)
            eq(n.db.session.running, false)
            n.HUD.SetMode("micro")
            local bar = find(e, "runHit")
            bar.runHit._scripts.OnEnter(bar.runHit)
            assert(table.concat(e.GameTooltip.lines):find(n.L.HUD_RUN_READY_HINT, 1, true))
            n.HUD.SetMode("compact")
            n.Tracker.StartSession()
            eq(tile.readyHint:IsShown(), false)
            eq(tile.splitLbl1:IsShown(), true)
            eq(tile.splitLbl1:GetText(), n.L.RAW_GOLD)
            e.state.now = e.state.now + 15
            n.Tracker.PauseSession()
            n.Window.Show("session")
            local session = find(e, "slotRows")
            eq(session.lootEmpty:GetText(), n.L.LOOT_PAUSED)
            eq(session.playBtn.label:GetText(), n.L.BTN_RESUME)
            eq(tile.playBtn.label:GetText(), n.L.BTN_RESUME)
            tile.playBtn._scripts.OnEnter(tile.playBtn)
            assert(table.concat(e.GameTooltip.lines):find(n.L.TIP_RESUME, 1, true))
            n.Tracker.StartSession()
            eq(session.lootEmpty:GetText(), n.L.LOOT_WAIT)
        end
    end)

    test("English and German messages keep all format placeholders in the same order", function()
        local _, en = boot({ locale = "enUS" })
        local _, de = boot({ locale = "deDE" })
        local function placeholders(s)
            local fields = {}
            for spec in s:gmatch("%%[%d.]*[sdif%%]") do fields[#fields + 1] = spec end
            return table.concat(fields)
        end
        for k, s in pairs(en.L) do
            local translated = assert(rawget(de.L, k), k)
            eq(placeholders(translated), placeholders(s), k)
        end
        for k in pairs(de.L) do assert(rawget(en.L, k), k) end
    end)

    test("Idle ticker skips stats and active clock ticks skip loot sorting and price source probes", function()
        local e, n = boot()
        local function tick()
            e.state.now = e.state.now + 1
            for _, timer in ipairs(e.state.tickers) do timer.cb() end
        end
        n.HUD.SetShown(true)
        local hint = find(e, "runBlock").readyHint
        eq(hint:IsShown(), false)
        hint.SetFont = function() error("tick rebuilt the hint font") end
        local get = n.Tracker.GetStats
        n.Tracker.GetStats = function() error("idle poll") end
        tick()
        n.Tracker.GetStats = get
        n.Tracker.StartSession()
        n.Window.Show("session")
        tick() -- the first second turns Ready into a session and draws everything once
        local sort = n.Tracker.GetSortedItems
        n.Tracker.GetSortedItems = function() error("tick sorted loot") end
        tick()
        n.Tracker.GetSortedItems = sort
        n.Window.Show("prices")
        local available = n.Prices.IsAvailable
        n.Prices.IsAvailable = function() error("tick probed price source") end
        tick()
        n.Prices.IsAvailable = available
        n.Window.Toggle()
        n.HUD.SetShown(false)
        n.Tracker.GetStats = function() error("hidden view") end
        tick()
        n.Tracker.GetStats = get
    end)

    test("Identical gear tooltips distinguish characters across realms without showing their GUIDs", function()
        local link = "|cff1eff00|Hitem:10002::::::-19:111:60:::::::|h[Boots]|h|r"
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local function login(guid, realm, db)
                local e, n = boot({ playerGUID = guid, charName = "Vex", realm = realm, locale = locale,
                    savedDB = db, skipWorld = true })
                e.state.items[10002] = { id = 10002, name = "Boots", link = link, quality = 2,
                    icon = 132535, sellPrice = 8000, bindType = 1, classID = 4 }
                e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
                e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
                for _, t in ipairs(e.state.timers) do if t.delay == 1 then t.cb() end end
                n.Tracker.StartSession()
                e.state.bags[0].items[1] = { itemID = 10002, stackCount = 1, hyperlink = link, isBound = true, guid = "Loot-" .. guid }
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
                e.FireEvent("BAG_UPDATE_DELAYED")
                return e, n
            end
            for _, realms in ipairs({
                { "First", "Second", "Vex-First", "Vex-Second" },
                { "", "", "Vex (1)", "Vex (2)" },
                { "Same", "Same", "Vex-Same (1)", "Vex-Same (2)" },
            }) do
                local a, x = login("Player-1-AAAA", realms[1])
                a.FireEvent("PLAYER_LOGOUT")
                local e, n = login("Player-2-BBBB", realms[2], x.db)
                n.db.hud.showLootTicker = true
                n.HUD.SetShown(true)
                n.HUD.Refresh()
                local ticker = find(e, "lootBlock")
                for i = 1, 2 do
                    local row = ticker.lootRows[i]
                    row._scripts.OnEnter(row)
                    local tip = table.concat(e.GameTooltip.lines, "\n")
                    local owner = n.db.session.items[row._item.key].looter
                    assert(tip:find(n.L.LOOTED_BY, 1, true) and tip:find(realms[2 + owner], 1, true), tip)
                    assert(not tip:find("Player-", 1, true))
                    row._scripts.OnLeave(row)
                end
                n.Window.Show("session")
                local page = find(e, "slotRows")
                local first
                for i = 1, 2 do
                    local row = page.lootRows[i]
                    row:ShowLootTip()
                    local tip = table.concat(e.GameTooltip.lines, "\n")
                    local expected = realms[2 + row._entry.looter]
                    assert(tip:find(n.L.LOOTED_BY, 1, true) and tip:find(expected, 1, true), tip)
                    assert(not tip:find("Player-", 1, true))
                    if row._entry.looter == 1 then first = row end
                end
                assert(first)
                eq(#n.BagActions.ScanMerchant(), 1)
                first:Click("RightButton")
                assert(e.HIVEFarmItemPriceMenu and e.HIVEFarmItemPriceMenu:IsShown())
                e.HIVEFarmItemPriceMenu.removeBtn:Click()
                eq(#n.Tracker.GetSortedItems(), 1)
                eq(#n.BagActions.ScanMerchant(), 1, "removing the other row preserves the active character's offer")
            end
        end
    end)

    test("Loot hints distinguish pricing, permanent sale rules, undo and completed sales in both languages", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local L, link = n.L, "|cffffffff|Hitem:4338::::::::60:::::::|h[Mageweave Cloth]|h|r"
            e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
            e.state.items[4338] = { id = 4338, name = "Mageweave Cloth", link = link, quality = 1, icon = 132892,
                sellPrice = 250, bindType = 0, classID = 7 }
            e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 1000 end } } }
            n.Prices.OnAddonLoaded("Auctionator")
            n.Tracker.StartSession()
            n.Window.Show("session")
            local p = find(e, "slotRows")
            eq(#p.lootRows, 0)
            e.state.bags[0].items[1] = { itemID = 4338, stackCount = 1, hyperlink = link }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
            flushTimers(e)
            local r = assert(p.lootRows[1])
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")
            local function expect(badge, action, rule)
                eq(p.lootCount:GetText(), L.LOOT_ENTRY)
                eq(r.src:GetText(), badge)
                local click, always = p.LootHints(r._entry)
                eq(click or false, action or false)
                eq(always, rule)
                local tip = table.concat(e.GameTooltip.lines, "\n")
                assert(tip:find(L.TIP_ACT_PRICE_MENU, 1, true))
            end
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_AH, L.TIP_ACT_VENDOR_SESSION, L.TIP_ACT_VENDOR_PERM)
            r:Click()
            assert(e.HIVEFarmItemPriceMenu and e.HIVEFarmItemPriceMenu:IsShown())
            e.HIVEFarmItemPriceMenu.sessionBtn:Click()
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_VND, L.TIP_ACT_VENDOR_AUTO, L.TIP_ACT_VENDOR_PERM)
            eq(r._entry.unitValue, 250)
            eq(#n.BagActions.GetMerchantQueue(), 0, "changing the estimate cannot authorize sale")
            r._scripts.OnLeave(r)
            r:Click()
            e.HIVEFarmItemPriceMenu.sessionBtn:Click()
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_AH, L.TIP_ACT_VENDOR_SESSION, L.TIP_ACT_VENDOR_PERM)
            eq(r._entry.unitValue, 950)
            r:Click("RightButton")
            e.HIVEFarmItemPriceMenu.sellSwitch:Click()
            e.HIVEFarmItemPriceMenu:Hide()
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_RULE, false, L.TIP_ACT_VENDOR_CLEAR)
            eq(#n.BagActions.GetMerchantQueue(), 1)
            r:Click()
            eq(r._entry.forcedVendor, nil, "no hidden price override under a permanent rule")
            eq(#e.state.soldItems, 0)
            e.HIVEFarmItemPriceMenu.optAuto:Click()
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_AH, L.TIP_ACT_VENDOR_SESSION, L.TIP_ACT_VENDOR_PERM)
            eq(#n.BagActions.GetMerchantQueue(), 0)
            r:Click("RightButton")
            e.HIVEFarmItemPriceMenu.sellSwitch:Click()
            e.HIVEFarmItemPriceMenu:Hide()
            eq(n.BagActions.SellBatch(), 1)
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_SOLD, false, L.TIP_ACT_VENDOR_CLEAR)
            r:Click("RightButton")
            e.HIVEFarmItemPriceMenu.optAuto:Click()
            r._scripts.OnEnter(r)
            expect(L.SRC_CHIP_SOLD, false, L.TIP_ACT_VENDOR_FUTURE)
            eq(r._entry.forcedVendor, nil)
            eq(r._entry.totalValue, 250)
        end
    end)

    test("Reset is blocked in every instance and whenever the client cannot determine location", function()
        local e, n = boot()
        for _, value in ipairs({ "pvp", "arena", "party", "raid" }) do
            e.state.inInstance, e.state.instanceType = true, value
            eq(n.Lockouts.TriggerReset(true), false)
        end
        e.IsInInstance = function() error("transition") end
        eq(n.Lockouts.CanReset(), false)
        e.IsInInstance = nil
        eq(n.Lockouts.CanReset(), false)
        eq(e.state.resetCalls, 0)
    end)

    test("Tour and help teach the current HUD buttons first and preview clicks leave the active session alone", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local tour = e.HIVEFarmTour
            n.Tracker.StartSession()
            local session = n.db.session
            for _, mode in ipairs({ "compact", "micro" }) do
                n.HUD.SetMode(mode)
                n.Tour.Show()
                local micro = mode == "micro"
                local icon = micro and "expand" or "collapse"
                local demo = micro and tour.demoMicro or tour.demoCompact
                eq(tour.hint, nil)
                eq(demo.swapBtn.ico._farmGlyph, icon)
                eq(demo.menuBtn, nil, "only the real menu shortcut belongs in the tour")
                local anchor, _, _, x, y = tour:GetPoint()
                eq(anchor, "TOP")
                local first = #e.state.chat + 1
                n.HandleSlash("help")
                assert(e.state.chat[first]:find(n.Media.Icon(icon), 1, true))
                assert(e.state.chat[first]:find(n.Media.Icon("gear"), 1, true))
                demo.swapBtn:Click()
                eq(n.Tour.GetSelectedMode(), micro and "compact" or "micro")
                local changed = micro and tour.demoCompact or tour.demoMicro
                eq(changed:IsShown(), true)
                eq(tour:GetPoint(), anchor)
                eq(select(4, tour:GetPoint()), x)
                eq(select(5, tour:GetPoint()), y)
                eq(n.db.hud.mode, mode)
                eq(tour.menuBtn.ico._farmGlyph, "gear")
                eq(tour.menuBtn.command:GetText(), "/hf")
                tour.menuBtn:Click()
                eq(tour:IsShown(), false)
                eq(e.HIVEFarmWindow:IsShown(), true)
                eq(n.db.hud.mode, mode)
                eq(n.db.hud.shown, false)
                eq(n.db.session, session)
                eq(session.running, true)
            end
            n.Tour.Show()
            tour._scripts.OnDragStop(tour)
            eq(tour:GetPoint(), "TOPLEFT")
            local top = select(5, tour:GetPoint())
            tour.demoCompact.swapBtn:Click()
            eq(select(5, tour:GetPoint()), top, "a dragged tour keeps its top edge too")
        end
    end)

    local function lockPoint(region, point, parent, anchor, x, y)
        local p, owner, relative, dx, dy = region:GetPoint()
        eq(#region._points, 1)
        eq(p, point)
        eq(owner, parent)
        eq(relative, anchor)
        eq(dx, x)
        eq(dy, y)
    end

    test("Below the cap the visit count and five marks share one line in both layouts", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n = boot({ locale = locale })
            e.UIParent:SetScale(768 / 1080)
            local c = n.UI.COLOR
            n.db.hud.lockoutDisplay = "always"
            n.HUD.SetShown(true)
            n.Window.Show("session")
            for count = 0, 4 do
                if count > 0 then n.Lockouts.RecordSlot("Stratholme", 329) end
                eq(n.Lockouts.StartText(count, 240), "")
                eq(n.Lockouts.CountText(count, 240), count .. "/5")
                eq(n.Lockouts.StartText(count, 240, true), count .. "/5")
                for _, mode in ipairs({ "compact", "micro" }) do
                    n.HUD.SetMode(mode)
                    local micro = mode == "micro"
                    local box = micro and find(e, "runFs") or n.HUD.View.compact
                    eq(box.lockMeta:IsShown(), false)
                    eq(box.lockGlyph:IsShown(), false)
                    eq(box.lockClock, nil)
                    eq(box.lockCountFs:IsVisible(), true)
                    eq(box.lockCountFs:GetText(), count .. "/5")
                    eq(box.lockCountFs._font[2], micro and 12 or 13)
                    local color = count == 4 and c.amber or c.text2
                    for j = 1, 3 do eq(box.lockCountFs._textColor[j], color[j]) end
                    if micro then
                        lockPoint(box.pipBox, "RIGHT", box.resetBtn, "LEFT", -6, 0)
                        lockPoint(box.lockCountFs, "RIGHT", box.pipBox, "RIGHT", 0, 0)
                        eq(box.pipBox:GetWidth(), 80)
                    else
                        lockPoint(box.lockCountFs, "LEFT", box.lockBlock, "TOPLEFT", 2, -18)
                    end
                    for i, mark in ipairs(box.pips) do
                        eq(mark:IsVisible(), true)
                        eq(mark:GetWidth(), micro and 9 or 21)
                        eq(mark:GetHeight(), micro and 4 or 6)
                        if micro then
                            lockPoint(mark, "LEFT", box.pipBox, "LEFT", (i - 1) * 11, 0)
                        else
                            lockPoint(mark, "LEFT", box.lockBlock, "TOPLEFT", 32 + (i - 1) * 24, -18)
                        end
                        local ink = i > count and c.edge2 or count == 4 and c.amber or c.gold
                        for j = 1, 3 do eq(mark._color[j], ink[j]) end
                    end
                end
            end
            n.HUD.SetMode("compact")
            local hud, session = n.HUD.View.compact, find(e, "slotRows")
            eq(session.lockCount:GetText(), "")
            eq(session.slotRows[4]:IsShown(), true)
            eq(session.slotRows[5]:IsShown(), false, "no filler for a visit that did not happen")
            n.Lockouts.ShowLockoutTooltip(hud)
            assert(table.concat(e.GameTooltip.lines):find(n.L.TIP_LOCKOUT_EST, 1, true))
            e.SlashCmdList.HIVEFARM("status")
            assert(e.state.chat[#e.state.chat]:find("4/5", 1, true))
        end
    end)

    test("Upgrade only timestamps an existing visit with the exact logged exit or matched run, never an old deleted copy", function()
        local at, name, key = 1700004000, "Shared", "Shared-ForeverEU"
        local savedVisit = { instanceID = 209, enteredAt = at - 3710, exitedAt = at - 3200,
            counted = true, dirty = true, inside = false }
        local function row(age, unknown)
            return { time = at - age, name = "Zul'Farrak", instanceID = 209, char = name, owner = not unknown and key or nil }
        end
        local db = {
            activeInstances = { [key] = savedVisit },
            lockouts = { row(4300), row(4200), row(4000), row(3800), row(3710, true), row(3000) },
            runHistory = {
                { instanceID = 209, owner = key, at = at - 3500, duration = 800 },
                { instanceID = 209, owner = "Shared-Other", at = at - 3300, duration = 900 },
                { instanceID = 349, owner = key, at = at - 3200, duration = 800 },
                { instanceID = 209, owner = key, at = at - 3200, duration = 599 },
                { instanceID = 209, owner = key, at = at - 1200, duration = 330 },
            },
        }
        local e, n = boot({ playerGUID = "Player-1-D00D", charName = name, now = at, savedDB = db })
        local list, count, _, expiry = n.Lockouts.GetSlots()
        eq(count, 3)
        eq(expiry, 100)
        eq(list[1].time, at - 4300)
        eq(list[2].time, at - 3710)
        eq(list[2].owner, n.CharKey())
        eq(list[3].time, at - 3000)
        n.Lockouts.ClearAll()
        e.FireEvent("PLAYER_LOGOUT")
        local _, m = boot({ playerGUID = "Player-1-D00D", charName = name, now = at + 1, savedDB = db })
        eq(#m.Lockouts.GetSlots(), 0)
    end)

    test("An older inside logout with a blank realm can resume its own timer and visit without copying its bags", function()
        local start = 1700000000
        local e, n = boot({ charName = "Shared", realm = "", now = start })
        local owner = n.CharKey()
        visit(e, 209, "Zul'Farrak")
        n.Tracker.StartSession()
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = start + 310
        e.C_UI.Reload()
        e.FireEvent("PLAYER_LOGOUT")
        n.db.lockouts[1].lastAt = nil
        n.db.session.lootGuids[owner].unknown = { key = "item:10002:0", count = 1 }
        local f, m = boot({ charName = "Shared", realm = "", playerGUID = "Player-1-CBAD", now = start + 345,
            savedDB = n.db, skipWorld = true })
        f.state.inInstance, f.state.instanceType, f.state.instanceID, f.state.instanceName = true, "party", 209, "Zul'Farrak"
        f.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        eq(#m.Lockouts.GetSlots(), 1)
        eq(m.db.lockouts[1].owner, m.CharKey())
        eq(m.db.run.owner, m.CharKey())
        eq(m.Tracker.GetRunState().elapsed, 310)
        eq(m.db.session.lootGuids[m.CharKey()].unknown, nil)
        f.UnitGUID = function() error("unavailable after login") end
        f.UnitName = function() return "Other" end
        eq(m.CharKey(), "Player-1-CBAD")
    end)

    test("Five group logouts with a reset alt keep all five visits after the first entry passes one hour", function()
        local start, db = 1700000000
        local main, alt = "Player-1-A5001", "Player-1-A5002"
        -- The client can expose the same display name and an empty realm.
        -- The two characters must still have independent bags and timers.
        local function login(uid, after, inside)
            local e, n = boot({ playerGUID = uid, charName = "Shared", realm = "", locale = "deDE",
                skipWorld = true, savedDB = db, now = start + after })
            db = n.db
            e.state.inGroup, e.state.isLeader = true, uid == alt
            e.state.inInstance, e.state.instanceType = inside, inside and "party" or "none"
            e.state.instanceID, e.state.instanceName = inside and 209 or 0, inside and "Zul'Farrak" or ""
            e.state.resting = not inside
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            return e, n
        end
        for i = 1, 5 do
            local elapsed = (i - 1) * 750
            local e, n = login(main, elapsed, true)
            eq(n.CharKey(), main)
            if i == 1 then n.Tracker.StartSession() end
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = start + elapsed + 600
            local rows, count = n.Lockouts.GetSlots()
            eq(count, i)
            eq(select(2, n.Lockouts.TimeLeft(rows[i], e.state.now)), true)
            e.FireEvent("PLAYER_LOGOUT")
            local a, x = login(alt, elapsed + 30 + 600, false)
            eq(x.CharKey(), alt)
            eq(select(2, x.Lockouts.GetSlots()), i)
            eq(db.run, nil)
            assert(db.parkedRuns[main])
            local warnings = 0
            a.FireEvent("GROUP_ROSTER_UPDATE")
            for _, msg in ipairs(a.state.chat) do
                if msg:find(x.L.MSG_ALT_RESET_RISK, 1, true) then warnings = warnings + 1 end
            end
            eq(warnings, i >= 5 and 1 or 0, "the farmer's re-login still fits at 4/5")
            eq(x.Lockouts.CanReset(), i < 5)
            if i == 4 then
                eq(x.Lockouts.TriggerReset(), true, "4/5 leaves the fifth entry for the farmer")
                eq(a.state.resetCalls, 1)
            end
            if i == 5 then
                local line
                for _, msg in ipairs(a.state.chat) do
                    if msg:find(x.L.MSG_ALT_RESET_RISK, 1, true) then line = msg end
                end
                assert(line:find("5/5", 1, true), "the chat warning names the full limit")
                eq(select(4, x.Lockouts.GetSlots()), 570, "use last logout, not entry")
                eq(x.Lockouts.TriggerReset(), false)
                eq(a.state.resetCalls, 0)
            end
            -- A manual reset through WoW can bypass the Farm button.
            a.FireEvent("CHAT_MSG_SYSTEM", a.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
            eq(db.activeInstances[main].resetOffline, true)
            eq(#x.Lockouts.GetSlots(), i)
            a.FireEvent("PLAYER_LOGOUT")
        end
        local e, n = login(main, 3750, false)
        eq(#n.Tracker.GetRunHistory(), 5)
        eq(select(2, n.Lockouts.GetSlots()), 5, "a return to town doesn't burn or free a slot")
        eq(select(4, n.Lockouts.GetSlots()), 450)
        e.state.now = start + 4199
        eq(select(2, n.Lockouts.GetSlots()), 5)
        e.state.now = start + 4200
        eq(select(2, n.Lockouts.GetSlots()), 4)
    end)

    test("A complete roster excludes an unrelated group from the alt reset warning", function()
        local e, n = boot({ playerGUID = "Player-1-A5001", now = 1700000000 })
        e.state.inGroup = true
        for i = 1, 3 do n.Lockouts.RecordSlot("Maraudon", 349, e.state.now - 120 * i) end
        visit(e, 209, "Zul'Farrak")
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.FireEvent("PLAYER_LOGOUT")
        local f, y = boot({ playerGUID = "Player-1-A5003", savedDB = n.db, now = e.state.now + 12 })
        f.state.inGroup = true
        visit(f, 349, "Maraudon")
        f.FireEvent("PLAYER_REGEN_DISABLED")
        f.FireEvent("PLAYER_LOGOUT")
        eq(#y.Lockouts.GetSlots(), 5)
        local a, x = boot({ playerGUID = "Player-1-A5002", savedDB = n.db, now = e.state.now + 30, skipWorld = true })
        a.state.inGroup, a.state.isLeader = true, true
        local reads = 0
        a.GetNumGroupMembers = function() reads = reads + 1; return 2 end
        a.state.partyUnits.party1 = { name = "Other", guid = "Player-1-1234" }
        a.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        x.HUD.SetShown(true)
        local function risk()
            local tip = find(a, "lockMeta")
            x.Lockouts.ResetTooltip(tip)
            return table.concat(a.GameTooltip.lines):find(x.L.MSG_ALT_RESET_RISK, 1, true) ~= nil
        end
        local function warned()
            for _, line in ipairs(a.state.chat) do
                if line:find(x.L.MSG_ALT_RESET_RISK, 1, true) then return true end
            end
            return false
        end
        eq(select(2, x.Lockouts.CanReset()), "capped")
        eq(warned(), false)
        eq(risk(), false)
        local before = reads
        for _ = 1, 60 do eq(select(2, x.Lockouts.CanReset(false, 5)), "capped") end
        eq(reads, before, "the HUD does not walk the roster every second")
        a.state.partyUnits.party1.guid = nil
        a.FireEvent("GROUP_ROSTER_UPDATE")
        eq(warned(), true, "unknown party membership keeps the safety check")
        eq(risk(), true)
        a.state.partyUnits.party1.guid = "Player-1-1234"
        eq(risk(), false, "the tooltip always checks live")
        a.state.partyUnits.party1.guid = "Player-1-A5001"
        eq(risk(), true)
    end)

    test("Early combat in Ready starts the run but spot time starts with gold tracking", function()
        for _, mode in ipairs({ "after", "during", "never", "pause", "resume" }) do
            local e, n = boot({ locale = "enUS", now = 1700000000 })
            visit(e, 0)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 4
            if mode ~= "after" and mode ~= "never" then n.Tracker.StartSession() end
            e.state.now = e.state.now + 2
            if mode == "pause" or mode == "resume" then n.Tracker.PauseSession() end
            e.state.now = e.state.now + 2
            if mode == "resume" then n.Tracker.StartSession() end
            e.state.now = e.state.now + 2
            visit(e, 209, "Zul'Farrak")
            if mode == "after" or mode == "pause" then n.Tracker.StartSession() end
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.state.now = e.state.now + 90
            visit(e)
            local last = n.Tracker.GetRunHistory()[1]
            local elapsed = n.Tracker.GetElapsed()
            eq(last.duration, mode == "pause" and 96 or mode == "resume" and 98 or 100, mode)
            eq(n.db.session.zoneElapsed["inst:209"] or 0, elapsed, mode)
            eq(elapsed, mode == "never" and 0 or mode == "after" and 90 or last.duration - 4, mode)
            eq(n.db.session.zoneRaw["inst:209"] or 0, mode == "never" and 0 or 10000, mode)
        end
    end)

    test("Ready retries a delayed map after the one-shot timer and returns to idle after resolution", function()
        for _, mode in ipairs({ "combat", "quiet", "unreadable", "outside" }) do
            local e, n = boot({ skipWorld = mode == "combat" })
            local original = e.IsInInstance
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 0, ""
            if mode == "unreadable" then e.IsInInstance = function() return nil, nil end end
            if mode == "combat" then
                e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
                e.FireEvent("PLAYER_REGEN_DISABLED")
                eq(n.Tracker.PendingMapStart(), e.state.now)
            else
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
            end
            e.state.now = e.state.now + 2
            for _, t in ipairs(e.state.timers) do if t.delay == 1 then t.cb() end end
            assert(n.Lockouts.NeedsZoneCheck())
            for _, t in ipairs(e.state.tickers) do t.cb() end
            eq(#n.Lockouts.GetSlots(), 0)
            e.IsInInstance = original
            if mode == "outside" then e.state.inInstance, e.state.instanceType = false, "none" end
            e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
            for _, t in ipairs(e.state.tickers) do t.cb() end
            eq(n.Tracker.PendingMapStart(), nil)
            assert(not n.Lockouts.NeedsZoneCheck())
            eq(n.db.session.running, false)
            eq(#n.Lockouts.GetSlots(), mode == "outside" and 0 or 1)
            if mode == "outside" then
                local reads = 0
                e.IsInInstance = function() reads = reads + 1; return false, "none" end
                for _, t in ipairs(e.state.tickers) do t.cb() end
                eq(reads, 0)
            elseif mode == "combat" then
                eq(n.Tracker.GetRunState().elapsed, 2)
                e.state.now = e.state.now + 43
                visit(e)
                eq(n.Tracker.GetRunHistory()[1].duration, 45)
                eq(n.db.bestRuns["209"].bestSec, 45)
            end
        end
    end)

    test("Best time flash retires after expiry without further server time reads at idle", function()
        local e, n = boot()
        for _, duration in ipairs({ 120, 90 }) do
            n.Tracker.StartRun(209, "Zul'Farrak", e.state.now)
            n.Tracker.MarkRunActivity()
            e.state.now = e.state.now + duration
            n.Tracker.FinishRun(e.state.now)
        end
        eq(n.Tracker.HasPBFlash(), true)
        e.state.now = e.state.now + 13
        for _, t in ipairs(e.state.tickers) do t.cb() end
        local reads = 0
        e.GetServerTime = function() reads = reads + 1; return e.state.now end
        for _ = 1, 60 do for _, t in ipairs(e.state.tickers) do t.cb() end end
        eq(reads, 0)
    end)

    test("Activity on a stopped clock cannot set, replace or flash a personal best", function()
        for _, mode in ipairs({ "first", "combat", "quiet", "loading", "inPull" }) do
            local e, n = boot()
            n.Tracker.StartSession()
            if mode ~= "first" then
                run(e, 0, 450, 209, "Zul'Farrak")
                e.FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak wurde zurückgesetzt.")
                e.FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak has been reset.")
                eq(n.db.bestRuns["209"].bestSec, 450)
            end
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 22
            e.state.combat = mode == "inPull"
            n.Tracker.PauseSession()
            if mode == "loading" then visit(e, 0) end
            if mode ~= "quiet" and mode ~= "inPull" then e.FireEvent("PLAYER_REGEN_DISABLED") end
            if mode == "loading" then visit(e, 209, "Zul'Farrak") end
            e.state.now = e.state.now + 300
            n.Tracker.StartSession()
            if mode == "inPull" then
                e.state.combat = false
                e.FireEvent("PLAYER_REGEN_ENABLED")
                e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
            end
            e.state.now = e.state.now + 22
            if mode ~= "quiet" then
                eq(n.Tracker.GetRunState().delta, nil)
                eq(select(4, n.Tracker.GetLiveRunClock()), nil)
            end
            visit(e)
            local rec = n.db.bestRuns["209"]
            local last = n.Tracker.GetRunHistory()[1]
            eq(last.duration, 44, mode)
            eq(last.isNewPB, mode == "quiet", mode)
            eq(last.measured, mode == "quiet", mode)
            if mode == "first" then eq(rec, nil)
            elseif mode == "quiet" then eq(rec.bestSec, 44)
            else
                eq(rec.bestSec, 450, mode)
                eq(rec.count, 1, mode)
                eq(last.delta, nil)
                eq(n.Tracker.HasPBFlash(), false)
            end
        end
    end)

    test("Reset alt warning follows the still-counted visit, late party roster and both HUD buttons", function()
        for _, mode in ipairs({ "late", "capped", "denied", "four", "expired", "reload", "solo", "unrelated" }) do
            local now = 1700000000
            local e, n = boot({ charName = "Farmer", now = now })
            e.state.inGroup = mode ~= "solo"
            -- Quiet modes run at 5/5 too, so only their own condition keeps them quiet.
            for i = 1, (mode == "four" or mode == "denied" or mode == "expired") and 3 or 4 do
                n.Lockouts.RecordSlot("Maraudon", 349, now - 60 * i)
            end
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = now + 240
            if mode == "reload" then e.C_UI.Reload() end
            e.FireEvent("PLAYER_LOGOUT")
            local gap = mode == "expired" and 3600 or (mode == "late" and 720 or 301)
            local a, x = boot({ charName = "Alt", locale = "enUS", now = e.state.now + gap, savedDB = n.db, skipWorld = true })
            a.state.isLeader = true
            if mode == "denied" then a.FireEvent("UI_ERROR_MESSAGE", 1, a.ERR_TOO_MANY_INSTANCES) end
            a.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            x.HUD.SetShown(true)
            x.Window.Show("session")
            local function warnings()
                local count = 0
                for _, msg in ipairs(a.state.chat) do
                    if msg:find(x.L.MSG_ALT_RESET_RISK, 1, true) then count = count + 1 end
                end
                return count
            end
            eq(warnings(), 0, "avoid warning a solo alt")
            a.state.inGroup = mode ~= "unrelated"
            a.FireEvent("GROUP_ROSTER_UPDATE")
            a.FireEvent("GROUP_ROSTER_UPDATE")
            local risk = mode == "late" or mode == "capped" or mode == "denied"
            eq(warnings(), risk and 1 or 0, mode)
            eq(x.Lockouts.CanReset(), mode == "four" or mode == "expired", mode)
            if not risk and mode ~= "four" and mode ~= "expired" then
                eq(select(2, x.Lockouts.CanReset()), "capped", mode)
                x.Lockouts.ResetTooltip(find(a, "lockMeta").resetBtn)
                assert(not table.concat(a.GameTooltip.lines):find(x.L.MSG_ALT_RESET_RISK, 1, true), mode)
            end
            if mode == "four" then
                -- The farmer's re-login takes the fifth entry, so 4/5 stays quiet.
                local hud = find(a, "lockMeta")
                x.Lockouts.ShowLockoutTooltip(hud)
                assert(not table.concat(a.GameTooltip.lines):find(x.L.MSG_ALT_RESET_RISK, 1, true))
                x.Lockouts.ResetTooltip(hud.resetBtn)
                local text = table.concat(a.GameTooltip.lines)
                assert(text:find("4/5", 1, true) and text:find(x.L.TIP_RESET_OK, 1, true))
                eq(hud.resetBtn._disabled, false)
                hud.resetBtn:Click()
                eq(a.state.resetCalls, 1, "one click resets at 4/5")
            end
            if risk then
                local hud, session = find(a, "lockMeta"), find(a, "slotRows")
                x.Lockouts.ShowLockoutTooltip(hud)
                assert(table.concat(a.GameTooltip.lines):find(x.L.MSG_ALT_RESET_RISK, 1, true))
                local function check(button)
                    eq(button._disabled, true, mode)
                    button._scripts.OnEnter(button)
                    local text = table.concat(a.GameTooltip.lines)
                    assert(text:find(x.L.MSG_ALT_RESET_RISK, 1, true))
                    assert(text:find(x.L.TIP_SHIFT_FORCE_KEY, 1, true))
                    assert(not text:find(x.L.TIP_RESET_OK, 1, true))
                    if mode == "late" then assert(text:find("5/5", 1, true) and not text:find("4/5", 1, true)) end
                    if mode == "denied" then assert(text:find(x.L.TIP_LOCKOUT_SERVER, 1, true)) end
                    button:Click()
                    eq(a.state.resetCalls, 0)
                    local msg = a.state.chat[#a.state.chat]
                    local warning = assert(msg:find(x.L.MSG_ALT_RESET_RISK, 1, true))
                    local wait = x.L.MSG_RESET_BLOCKED_CAPPED:match("^[^%%]+")
                    if mode == "denied" then
                        assert(msg:find(x.L.TIP_LOCKOUT_SERVER, 1, true) < warning)
                        assert(not msg:find(wait, 1, true))
                    else
                        assert(msg:find(wait, 1, true) > warning, "the chat names the wait")
                    end
                end
                check(hud.resetBtn)
                check(session.resetBtn)
                x.HUD.SetMode("micro")
                local micro = find(a, "runFs")
                check(micro.resetBtn)
                a.state.shiftDown, a.state.combat = true, true
                micro.resetBtn:Click()
                a.state.combat, a.state.isLeader = false, false
                micro.resetBtn:Click()
                eq(a.state.resetCalls, 0, "shift never bypasses combat or leadership")
                a.state.isLeader = true
                micro.resetBtn:Click()
                eq(a.state.resetCalls, 1, "a deliberate override is possible")
                local parked = x.db.activeInstances[n.CharKey()]
                a.FireEvent("CHAT_MSG_SYSTEM", a.INSTANCE_RESET_SUCCESS:format("Maraudon"))
                eq(parked.resetOffline, nil, "a different dungeon cannot retire this one")
                a.FireEvent("CHAT_MSG_SYSTEM", a.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
                eq(parked.resetOffline, true)
                x.Lockouts.ResetTooltip(micro.resetBtn)
                assert(not table.concat(a.GameTooltip.lines):find(x.L.MSG_ALT_RESET_RISK, 1, true))
            end
        end
    end)

    test("A partial reset never turns the untouched dungeon into a fresh copy on a later zone check", function()
        for _, when in ipairs({ "reload", "zone", "denied", "leader", "failedLast" }) do
            local e, n = boot({ locale = "enUS", now = 1700000000 })
            n.Tracker.StartSession()
            for _, map in ipairs({ { 349, "Maraudon" }, { 209, "Zul'Farrak" } }) do
                visit(e, map[1], map[2])
                e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
                e.state.now = e.state.now + 150
                visit(e)
            end
            local failure = e.INSTANCE_RESET_FAILED:format("Maraudon")
            if when ~= "failedLast" then e.FireEvent("CHAT_MSG_SYSTEM", failure) end
            if when == "leader" then
                e.state.inGroup, e.state.isLeader = true, false
                e.state.partyUnits.party1 = { name = "Lead", realm = "Rider", guid = "Player-1-A100", isLeader = true }
                e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:209:Zul'Farrak", "PARTY", "Lead Rider-ForeverEU")
            else
                e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
            end
            if when == "failedLast" then e.FireEvent("CHAT_MSG_SYSTEM", failure) end
            if when == "denied" then e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES) end
            local denied = n.db.entryDeniedUntil
            visit(e, 349, "Maraudon")
            eq(#n.Lockouts.GetSlots(), 2, when)
            eq(n.db.run.continuation, true)
            if when == "reload" or when == "denied" then
                e.C_UI.Reload()
                e.FireEvent("PLAYER_LOGOUT")
                e, n = boot({ locale = "enUS", now = e.state.now + 10, savedDB = n.db, skipWorld = true })
                e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 349, "Maraudon"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            end
            for _ = 1, 2 do e.FireEvent("ZONE_CHANGED_NEW_AREA") end
            e.FireEvent("PLAYER_REGEN_DISABLED")
            eq(#n.Lockouts.GetSlots(), 2, when)
            eq(n.db.entryDeniedUntil, denied, when)
            eq(n.db.run.continuation, true, when)
            e.state.now = e.state.now + 120
            visit(e)
            eq(#n.Tracker.GetRunHistory(), 2, when)
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("PLAYER_REGEN_DISABLED")
            eq(#n.Lockouts.GetSlots(), 3, when)
            eq(n.db.entryDeniedUntil, nil, when)
            eq(n.db.run.continuation, nil, when)
        end
    end)

    test("Group reset confirmations close each dungeon separately and leave the fourth visit resettable", function()
        local farmer, alt = "Player-1-123F", "Player-1-123A"
        for _, mode in ipairs({ "olderFirst", "currentFirst", "partial", "olderOnly", "otherGroup", "failed", "solo" }) do
            local e, n = boot({ playerGUID = farmer, locale = "enUS", now = 1700000000 })
            n.Tracker.StartSession()
            for _, map in ipairs({ { 349, "Maraudon" }, { 229, "Blackrock Spire" }, { 230, "Blackrock Depths" } }) do
                e.state.inGroup = mode ~= "solo" or map[1] ~= 229
                visit(e, map[1], map[2])
                e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
                e.state.now = e.state.now + 150
                if map[1] ~= 230 then visit(e) end
            end
            e.FireEvent("PLAYER_LOGOUT")
            local function onAlt(saved, now)
                local a, x = boot({ playerGUID = alt, locale = "enUS", skipWorld = true, savedDB = saved, now = now })
                a.state.inGroup, a.state.isLeader = true, true
                a.GetNumGroupMembers = function() return 2 end
                a.state.partyUnits.party1 = { name = "Farmer", guid = farmer }
                if mode == "otherGroup" then a.state.partyUnits.party1.guid = "Player-1-BEEF" end
                if mode == "partial" then a.state.partyUnits.party1.guid = nil end
                a.FireEvent("PLAYER_ENTERING_WORLD", true, false)
                return a, x
            end
            local a, x = onAlt(n.db, e.state.now + 30)
            local success = a.INSTANCE_RESET_SUCCESS
            local current = success:format("Blackrock Depths")
            local older = (mode == "failed" and a.INSTANCE_RESET_FAILED or success):format("Blackrock Spire")
            if mode == "currentFirst" or mode == "partial" then a.FireEvent("CHAT_MSG_SYSTEM", current) end
            a.FireEvent("CHAT_MSG_SYSTEM", older)
            a.FireEvent("CHAT_MSG_SYSTEM", older)
            if mode == "olderFirst" then a.FireEvent("CHAT_MSG_SYSTEM", current) end
            local reset = mode ~= "otherGroup" and mode ~= "failed" and mode ~= "solo"
            local rows = x.Lockouts.GetSlots()
            eq(#rows, 3, mode)
            eq(rows[1].reset, nil, mode)
            eq(rows[2].reset == true, reset, mode)
            eq(rows[3].reset == true, reset and mode ~= "olderOnly", mode)
            eq(x.db.activeInstances[farmer].resetOffline, rows[3].reset, mode)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = boot({ playerGUID = farmer, locale = "enUS", now = a.state.now + 20, savedDB = x.db })
            f.state.inGroup = true
            visit(f, 229, "Blackrock Spire")
            f.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
            eq(#y.Lockouts.GetSlots(), reset and 4 or 3, mode)
            eq(y.db.run.continuation == true, not reset, mode)
            f.state.now = f.state.now + 120
            f.FireEvent("PLAYER_LOGOUT")
            a, x = onAlt(y.db, f.state.now + 20)
            -- At 4/5 the farmer's re-login still fits as the fifth entry.
            for _, line in ipairs(a.state.chat) do assert(not line:find(x.L.MSG_ALT_RESET_RISK, 1, true), mode) end
            eq(select(2, x.Lockouts.TriggerReset()), "ok", mode)
            eq(a.state.resetCalls, 1, mode)
        end
    end)

    test("Confirmed group resets separate copies after an exit and outlive an expired hourly row", function()
        for _, mode in ipairs({ "exit", "parked", "otherGroup", "failed", "solo", "leader" }) do
            local farmer, alt = "Player-1-123F", "Player-1-123A"
            local e, n = boot({ playerGUID = farmer, locale = "enUS", now = 1700000000 })
            n.Tracker.StartSession()
            e.state.inGroup = mode ~= "solo"
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
            e.state.now = e.state.now + 270
            local last = e.state.now
            if mode ~= "parked" then
                visit(e)
                e.state.now = last + 12
            end
            e.FireEvent("PLAYER_LOGOUT")
            eq(n.db.lockouts[1].lastAt, last, "time outside never extends a visit")

            local a, x = boot({ playerGUID = alt, locale = "enUS", skipWorld = true, savedDB = n.db,
                now = last + (mode == "parked" and 3610 or 30) })
            a.state.inGroup, a.state.isLeader = true, mode ~= "leader"
            a.GetNumGroupMembers = function() return mode == "leader" and 3 or 2 end
            a.state.partyUnits.party1 = { name = "Farmer", guid = mode == "otherGroup" and "Player-1-BEEF" or farmer }
            a.state.partyUnits.party2 = { name = "Lead", guid = "Player-1-BADD", isLeader = true }
            a.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            if mode == "leader" then
                a.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:209:Zul'Farrak", "PARTY", "Lead")
            else
                local line = mode == "failed" and a.INSTANCE_RESET_FAILED or a.INSTANCE_RESET_SUCCESS
                a.FireEvent("CHAT_MSG_SYSTEM", line:format("Zul'Farrak"))
            end
            local reset = mode == "exit" or mode == "parked" or mode == "leader"
            eq(x.db.activeInstances[farmer].resetOffline == true, reset, mode)
            a.FireEvent("PLAYER_LOGOUT")
            local f, y = boot({ playerGUID = farmer, locale = "enUS", now = a.state.now + 10, savedDB = x.db, skipWorld = true })
            f.state.inGroup = mode ~= "solo"
            f.state.inInstance, f.state.instanceType, f.state.instanceName, f.state.instanceID = true, "party", "Zul'Farrak", 209
            f.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            eq(y.Tracker.GetRunState().elapsed, reset and 0 or 270, mode)
            eq(y.Tracker.GetRunState().copper, reset and 0 or 20000, mode)
            f.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            f.state.now = f.state.now + 130
            visit(f)
            local history = y.Tracker.GetRunHistory()
            eq(#history, reset and 2 or 1, mode)
            eq(#y.Lockouts.GetSlots(), reset and mode ~= "parked" and 2 or 1, mode)
            eq(history[#history].duration, reset and 270 or 400, mode)
            eq(history[#history].copper, reset and 20000 or 30000, mode)
            if reset then
                eq(history[1].copper, 10000)
                eq(history[1].duration, 130)
            end
        end
    end)

    test("An outside reading on the first frame of a dungeon reload or reconnect needs confirmation", function()
        local function check(mode, reconnect)
            local e, n = boot({ locale = "enUS", now = 1700000000 })
            n.Tracker.StartSession()
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.state.now = e.state.now + 150
            if not reconnect and mode ~= "eventOnly" then e.C_UI.Reload() end
            e.FireEvent("PLAYER_LOGOUT")
            e, n = boot({ locale = "enUS", now = e.state.now + 10, savedDB = n.db, skipWorld = true })
            e.state.resting = mode == "city"
            e.FireEvent("PLAYER_ENTERING_WORLD", reconnect, not reconnect and mode ~= "hookOnly")
            eq(#n.Tracker.GetRunHistory(), 0, mode)
            eq(n.Tracker.waitingForMap, true, mode)
            eq(n.Lockouts.CanReset(), false, mode)
            eq(n.Lockouts.CanReset(true), false, mode)
            -- None of these guarantees the loading screen is over.
            e.FireEvent("ZONE_CHANGED")
            e.FireEvent("ZONE_CHANGED_INDOORS")
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("LOOT_READY")
            for _, t in ipairs(e.state.tickers) do t.cb() end
            eq(#n.Tracker.GetRunHistory(), 0, mode)
            eq(n.Lockouts.CanReset(true), false, mode)
            if mode ~= "city" and mode ~= "outside" then
                e.state.inInstance, e.state.instanceType = true, "party"
                e.state.instanceID = mode == "map" and 0 or mode == "other" and 349 or 209
                e.state.instanceName = mode == "other" and "Maraudon" or "Zul'Farrak"
            end
            if mode == "outside" then
                e.state.now = e.state.now + 1
                for _, t in ipairs(e.state.timers) do if t.delay == 1 then t.cb() end end
            elseif mode == "ticker" then
                for _, t in ipairs(e.state.tickers) do t.cb() end
            else
                e.FireEvent("LOADING_SCREEN_DISABLED")
            end
            if mode == "map" then
                eq(#n.Tracker.GetRunHistory(), 0)
                e.state.instanceID = 209
                e.FireEvent("ZONE_CHANGED")
            end
            assert(not n.Lockouts.NeedsZoneCheck(), mode)
            if mode == "city" or mode == "outside" or mode == "other" then
                local last = n.Tracker.GetRunHistory()[1]
                eq(last.duration, 150, mode)
                eq(last.copper, 10000, mode)
                if mode == "other" then eq(n.db.run.instanceID, 349) else eq(n.db.run, nil) end
                if mode == "city" then eq(n.db.session.autoPauseReason, "resting") end
            else
                eq(#n.Tracker.GetRunHistory(), 0, mode)
                e.state.now = e.state.now + 150
                e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
                visit(e)
                local last = n.Tracker.GetRunHistory()[1]
                eq(last.duration, 300, mode)
                eq(last.copper, 20000, mode)
                eq(n.db.session.zoneElapsed["inst:209"], 300, mode)
                eq(#n.Lockouts.GetSlots(), 1, mode)
            end
        end
        check("hookOnly", false)
        check("eventOnly", false)
        for _, mode in ipairs({ "same", "ticker", "map", "city", "outside", "other" }) do
            check(mode, false)
            check(mode, true)
        end
    end)

    test("A delayed map restarts the spot on a quiet reload without an extra visit", function()
        for _, event in ipairs({ "LOADING_SCREEN_DISABLED", "ZONE_CHANGED", "ticker", "transfer" }) do
            local e, n = boot({ locale = "enUS", now = 1700000000 })
            n.Tracker.StartSession()
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.state.now = e.state.now + 150
            if event ~= "transfer" then
                e.C_UI.Reload()
                e.FireEvent("PLAYER_LOGOUT")
                e, n = boot({ locale = "enUS", now = e.state.now + 15, savedDB = n.db, skipWorld = true })
            end
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 0, ""
            e.FireEvent("PLAYER_ENTERING_WORLD", false, event ~= "transfer")
            e.state.instanceID, e.state.instanceName = 209, "Zul'Farrak"
            if event == "ticker" then
                for _, t in ipairs(e.state.tickers) do t.cb() end
            else
                e.FireEvent(event == "transfer" and "LOADING_SCREEN_DISABLED" or event)
            end
            e.state.now = e.state.now + 150
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            visit(e)
            local last = n.Tracker.GetRunHistory()[1]
            eq(last.duration, 300, event)
            eq(n.db.session.zoneElapsed["inst:209"], 300, event)
            eq(n.db.session.zoneRaw["inst:209"], 20000, event)
            eq(#n.Lockouts.GetSlots(), 1, event)
        end
    end)

    test("A group relog or disconnect never proves a reset, even when the map arrives late", function()
        for _, event in ipairs({ "relog", "disconnect", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "LOADING_SCREEN_DISABLED", "timer", "outside" }) do
            local e, n = boot({ locale = "enUS" })
            e.state.inGroup = true
            n.Tracker.StartSession()
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold.")
            e.state.now = e.state.now + 210
            local late = event ~= "relog" and event ~= "disconnect" and event ~= "outside"
            if late then e.C_UI.Reload() elseif event == "relog" then e.FireEvent("PLAYER_CAMPING") end
            e.FireEvent("PLAYER_LOGOUT")
            local f, m = boot({ savedDB = n.db, now = e.state.now + 15, skipWorld = true, locale = "enUS" })
            f.state.inGroup = true
            if event ~= "outside" then
                f.state.inInstance, f.state.instanceType = true, "party"
                f.state.instanceID, f.state.instanceName = late and 0 or 209, late and "" or "Zul'Farrak"
            end
            f.FireEvent("PLAYER_ENTERING_WORLD", not late, late)
            if late then
                eq(m.db.run.instanceID, 209)
                eq(m.db.run.resumedAt, nil)
                eq(#m.Tracker.GetRunHistory(), 0)
                f.state.instanceID, f.state.instanceName = 209, "Zul'Farrak"
                if event == "timer" then
                    for _, timer in ipairs(f.state.timers) do if timer.delay == 1 then timer.cb() end end
                else f.FireEvent(event) end
            end
            if event == "outside" then
                f.FireEvent("LOADING_SCREEN_DISABLED")
                visit(f, 209, "Zul'Farrak")
                assert(m.db.run.continuation)
            else
                eq(#m.Tracker.GetBestRuns(), 0, event)
                eq(m.Tracker.GetRunState().elapsed, 210, event)
                eq(m.Tracker.GetRunState().copper, 10000, event)
            end
            eq(#m.Lockouts.GetSlots(), 1, event)
            f.FireEvent("PLAYER_REGEN_DISABLED")
            f.state.now = f.state.now + 170
            visit(f)
            eq(#m.Tracker.GetRunHistory(), 1, event)
            eq(m.Tracker.GetRunHistory()[1].duration, 380, event)
            eq(m.Tracker.GetRunHistory()[1].copper, 10000, event)
            eq(m.Tracker.GetRunHistory()[1].instanceID, 209, event)
        end
    end)

    test("An unreadable location cannot close a saved or running visit before the map is ready", function()
        for _, when in ipairs({ "error", "secret", "nil", "outside", "other", "active" }) do
            local e, n = boot({ locale = "enUS" })
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
            e.state.now = e.state.now + 180
            if when ~= "active" then
                e.FireEvent("PLAYER_LOGOUT")
                e, n = boot({ savedDB = n.db, now = e.state.now + 12, skipWorld = true, locale = "enUS" })
            end
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 0
            local get = e.IsInInstance
            if when == "error" or when == "active" then e.IsInInstance = function() error("loading") end
            elseif when == "secret" then e.state.secretValues["party"] = true
            elseif when == "nil" then e.IsInInstance = function() return nil, nil end end
            e.FireEvent("PLAYER_ENTERING_WORLD", false, when ~= "active")
            e.FireEvent("LOADING_SCREEN_DISABLED")
            eq(#n.Tracker.GetRunHistory(), 0, when)
            eq(n.db.run.instanceID, 209, when)
            eq(n.Lockouts.GetCurrentInstance().instanceID, 209, when)
            e.IsInInstance, e.state.secretValues["party"] = get, nil
            if when == "outside" then
                e.state.inInstance, e.state.instanceType, e.state.resting = false, "none", true
            else
                e.state.instanceID = when == "other" and 349 or 209
                e.state.instanceName = when == "other" and "Maraudon" or "Zul'Farrak"
            end
            e.FireEvent("LOADING_SCREEN_DISABLED")
            if when == "outside" or when == "other" then
                eq(n.Tracker.GetRunHistory()[1].duration, 180, when)
                eq(n.Tracker.GetRunHistory()[1].copper, 20000, when)
                if when == "outside" then
                    eq(n.db.run, nil)
                    eq(n.db.session.autoPauseReason, "resting")
                else
                    eq(n.db.run.instanceID, 349)
                    eq(n.Tracker.GetRunState().copper, 0)
                end
            else
                eq(n.Tracker.GetRunState().copper, 20000, when)
                eq(n.Tracker.GetRunState().paused, false, when)
                eq(#n.Tracker.GetRunHistory(), 0, when)
            end
            eq(#n.Lockouts.GetSlots(), when == "other" and 2 or 1, when)
        end
    end)

    test("Walking back in, a reload and the exit clock only affect the original copy", function()
        local e, n = boot({ locale = "enUS", now = 1700000000 })
        visit(e, 209, "Zul'Farrak")
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 600
        visit(e)
        e.state.now = e.state.now + 180
        eq(select(4, n.Lockouts.GetSlots()), 3420)
        visit(e, 209, "Zul'Farrak")
        e.C_UI.Reload()
        e.FireEvent("PLAYER_LOGOUT")
        local f, m = boot({ locale = "enUS", now = e.state.now + 35, skipWorld = true, savedDB = n.db })
        f.state.inInstance, f.state.instanceType, f.state.instanceID = true, "party", 209
        f.state.instanceName = "Zul'Farrak"
        f.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        eq(#m.Lockouts.GetSlots(), 1)
        f.state.now = f.state.now + 120
        visit(f)
        f.state.now = f.state.now + 60
        f.FireEvent("CHAT_MSG_SYSTEM", f.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
        eq(select(4, m.Lockouts.GetSlots()), 3540)
        eq(m.db.lockouts[1].time, 1700000000, "entry still identifies the original visit")
    end)

    test("Zul'Farrak: a server refusal at a locally estimated 4/5 wins on all surfaces and survives reload", function()
        local e, n = boot({ locale = "enUS" })
        n.HUD.SetShown(true)
        n.Window.Show("session")
        local now = e.state.now
        for _, age in ipairs({ 3408, 2330, 1640, 816 }) do
            n.Lockouts.RecordSlot("Zul'Farrak", 209, now - age)
        end
        local hud, session = find(e, "lockMeta"), find(e, "slotRows")
        local slots, used, free, nextIn = n.Lockouts.GetSlots()
        eq(used, 4)
        eq(free, 1)
        eq(#slots, 4)
        eq(nextIn, 192, "03:12 is when the oldest observed entry expires")
        eq(hud.lockCountFs:GetText(), "4/5")
        eq(hud.lockMeta:IsShown(), false)
        eq(hud.lockGlyph:IsShown(), false)
        e.FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak has been reset.")
        local lines = #e.state.chat
        e.FireEvent("CHAT_MSG_SYSTEM", "You have entered too many instances recently.")
        e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
        eq(#e.state.chat, lines + 1, "duplicate game notifications are coalesced")
        assert(not e.state.chat[#e.state.chat]:find("03:12", 1, true))
        slots, used, free, nextIn = n.Lockouts.GetSlots()
        eq(#slots, 4, "never invent a timestamp for a missing entry")
        eq(used, 5)
        eq(free, 0)
        eq(nextIn, nil)
        eq(hud.lockCountFs:GetText(), "5/5")
        eq(hud.lockMeta:GetText(), n.L.START_DENIED)
        eq(hud.resetBtn._disabled, true)
        eq(session.lockCount:GetText(), n.L.START_DENIED)
        eq(session.slotRows[5].name:GetText(), n.L.SLOT_UNKNOWN)
        eq(n.Lockouts.CanReset(), false)
        n.Lockouts.ShowLockoutTooltip(hud)
        assert(table.concat(e.GameTooltip.lines):find(n.L.TIP_LOCKOUT_SERVER, 1, true))
        n.HUD.SetMode("micro")
        local micro = find(e, "runFs")
        eq(micro.lockCountFs:GetText(), "5/5")
        eq(micro.lockMeta:GetText(), n.L.DENIED_BRIEF)
        eq(micro.lockGlyph:IsShown(), false)
        eq(micro.pips[1]:IsShown(), false)
        local f, m = boot({ locale = "enUS", savedDB = n.db, now = now + 4 })
        eq(select(5, m.Lockouts.GetSlots()), true)
        f.state.now = now + 192
        eq(select(5, m.Lockouts.GetSlots()), true, "one local expiry cannot undo a server denial")
        eq(select(2, m.Lockouts.GetSlots()), 5)
        eq(#m.Lockouts.GetSlots(), 3)
        f.state.now = now + 3600
        eq(select(5, m.Lockouts.GetSlots()), false)
        eq(select(2, m.Lockouts.GetSlots()), 0)
    end)

    test("A German portal refusal without a global string or known prior entries does not invent an hour", function()
        local e, n = boot({ locale = "deDE" })
        e.ERR_TOO_MANY_INSTANCES = nil
        e.FireEvent("UI_ERROR_MESSAGE", 1, "Ihr seid nicht in einer Schlachtzugsgruppe.")
        eq(select(2, n.Lockouts.GetSlots()), 0)
        e.FireEvent("CHAT_MSG_SYSTEM", "Ihr habt in letzter Zeit zu viele Instanzen betreten.")
        local list, count, free, nextIn, denied = n.Lockouts.GetSlots()
        eq(#list, 0)
        eq(count, 5)
        eq(free, 0)
        eq(denied, true)
        eq(nextIn, nil)
        eq(n.Lockouts.StartText(count, nextIn), "Eintritt abgelehnt")
        visit(e, 209, "Zul'Farrak")
        eq(select(5, n.Lockouts.GetSlots()), true)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(select(5, n.Lockouts.GetSlots()), false)
        eq(select(2, n.Lockouts.GetSlots()), 1)
    end)

    test("A refusal at 5/5 outlives local timers, a reset, a bounced transfer and a city return", function()
        for _, event in ipairs({ "UI_ERROR_MESSAGE", "UI_ERROR_POPUP", "UI_INFO_MESSAGE", "CHAT_MSG_SYSTEM" }) do
            local e, n = boot({ locale = "enUS" })
            local now = e.state.now
            local function blocked()
                if event == "CHAT_MSG_SYSTEM" then e.FireEvent(event, "You have entered too many instances recently.")
                else e.FireEvent(event, 1, e.ERR_TOO_MANY_INSTANCES) end
            end
            local signals = 0
            n.On("LOCKOUT_SLOT_FREED", function() signals = signals + 1 end)
            for _, age in ipairs({ 3599, 3597, 2200, 1400, 600 }) do n.Lockouts.RecordSlot("Stratholme", 329, now - age) end
            local expiry = e.state.timers[1]
            blocked()
            local _, count, _, nextIn, denied = n.Lockouts.GetSlots()
            eq(count, 5, event)
            eq(denied, true)
            eq(nextIn, nil)
            eq(n.Lockouts.CanReset(), false)
            e.state.now = now + 2
            expiry.cb()
            eq(signals, 0)
            eq(select(5, n.Lockouts.GetSlots()), true)
            eq(#n.Lockouts.GetSlots(), 4)
            e.FireEvent("CHAT_MSG_SYSTEM", "Stratholme has been reset.")
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("LOADING_SCREEN_DISABLED")
            eq(#n.Lockouts.GetSlots(), 4)
            e.state.now = now + 4
            blocked()
            visit(e)
            e.state.resting = true
            e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            eq(n.Lockouts.CanReset(), false)
            eq(select(5, n.Lockouts.GetSlots()), true)
            eq(#n.Lockouts.GetSlots(), 3)
            eq(signals, 0)
            eq(#n.db.runHistory, 0)
            e.state.resting = false
            e.state.now = now + 70
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("LOOT_READY")
            e.FireEvent("LOOT_OPENED")
            eq(select(5, n.Lockouts.GetSlots()), false)
            eq(#n.Lockouts.GetSlots(), 4, "a real fresh copy is counted once")
            eq(n.db.lockouts[4].time, now + 70, "confirmed slot uses the portal timestamp")
        end
    end)

    test("A late portal refusal cancels only the bounced transfer and a bag container cannot clear it", function()
        for _, when in ipairs({ "inside", "outside", "reentry", "active" }) do
            local e, n = boot({ locale = "enUS" })
            local signals = 0
            n.On("LOCKOUT_SLOT_FREED", function() signals = signals + 1 end)
            for i = 1, 4 do n.Lockouts.RecordSlot("Stratholme", 329, e.state.now - i * 120) end
            visit(e, 209, "Zul'Farrak")
            eq(#n.Lockouts.GetSlots(), 5)
            if when == "outside" then visit(e)
            elseif when == "reentry" then visit(e); visit(e, 209, "Zul'Farrak")
            elseif when == "active" then e.FireEvent("PLAYER_REGEN_DISABLED") end
            e.state.now = e.state.now + 3
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            visit(e)
            local real = when == "reentry" or when == "active"
            eq(#n.Lockouts.GetSlots(), real and 5 or 4, when)
            eq(signals, 0)
            eq(select(5, n.Lockouts.GetSlots()), true)
            e.state.now = e.state.now + 30
            visit(e, 209, "Zul'Farrak")
            e.FireEvent("LOOT_READY", true)
            e.FireEvent("LOOT_OPENED", true, true)
            e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.")
            e.FireEvent("LOOT_CLOSED")
            eq(select(5, n.Lockouts.GetSlots()), true, when)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            eq(select(5, n.Lockouts.GetSlots()), real, when)
            eq(#n.Lockouts.GetSlots(), 5)
        end
    end)

    test("A delayed first portal while idle is captured after loading, without double counting", function()
        for _, useTimer in ipairs({ false, true }) do
            local e, n = boot()
            e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            if useTimer then e.state.timers[#e.state.timers].cb() else e.FireEvent("LOADING_SCREEN_DISABLED") end
            eq(#n.Lockouts.GetSlots(), 1)
            e.FireEvent("LOADING_SCREEN_DISABLED")
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            eq(#n.Lockouts.GetSlots(), 1)
        end
    end)

    test("An immediate entry counts once, real resets do not erase slots, and the next possible start uses the rolling hour", function()
        local e, n = boot()
        local now = e.state.now
        for _, age in ipairs({ 2815, 2450, 1600, 1200 }) do n.Lockouts.RecordSlot("Maraudon", 349, now - age) end
        eq(select(4, n.Lockouts.GetSlots()), 785)
        visit(e, 209, "Zul'Farrak")
        eq(select(3, n.Lockouts.GetSlots()), 0)
        e.FireEvent("LOOT_READY")
        visit(e)
        e.FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak has been reset.")
        eq(select(4, n.Lockouts.GetSlots()), 785)
        e.state.now = now + 784
        eq(select(4, n.Lockouts.GetSlots()), 1)
        e.state.now = now + 785
        eq(select(3, n.Lockouts.GetSlots()), 1)
        visit(e, 209, "Zul'Farrak")
        eq(select(3, n.Lockouts.GetSlots()), 0)
        n.Lockouts.RecordSlot("Stratholme", 329)
        eq(select(4, n.Lockouts.GetSlots()), 1215, "two of six entries must expire")
        local current = n.Lockouts.GetSlots()
        eq(#current, 6)
        n.Lockouts.RecordSlot("Late pull", 999, e.state.now - 3601)
        eq(#current, 6, "expired entries are never temporarily counted")
    end)

    test("Returning to an unreset map and a long corpse run do not burn duplicate slots", function()
        local e, n = boot()
        visit(e, 349, "Maraudon")
        e.FireEvent("LOOT_READY")
        visit(e)
        visit(e, 329, "Stratholme")
        visit(e)
        visit(e, 349, "Maraudon")
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(select(2, n.Lockouts.GetSlots()), 2)
        visit(e)
        e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
        visit(e, 349, "Maraudon")
        eq(select(2, n.Lockouts.GetSlots()), 3)
        e.state.now = e.state.now + 3700
        e.UnitIsDeadOrGhost = function() return true end
        visit(e)
        e.UnitIsDeadOrGhost = function() return false end
        visit(e, 349, "Maraudon")
        e.FireEvent("LOOT_READY")
        eq(select(2, n.Lockouts.GetSlots()), 1, "the current copy survives a corpse run")
    end)

    test("Large figures stand in Inter as drawn, small text in the fitted face, and an unknown new file falls back", function()
        local e, n = boot()
        local fs = e.UIParent:CreateFontString()
        for _, case in ipairs({ { 15, "strong", "FONT_STRONG" }, { 17, "num", "FONT_LARGE" },
            { 22, "strong", "FONT_LARGE" }, { 24, "body", "FONT_BODY" }, { 28, "title", "FONT_TITLE" } }) do
            n.Media.SetFont(fs, case[1], case[2])
            eq(fs._font[1], n.Media[case[3]], case[1] .. " " .. case[2])
        end
        -- A cut for one size only where that many pixels are drawn, and again after a change of scale.
        e.UIParent:SetScale(768 / 1080)
        for _, size in ipairs({ 12, 13, 14, 16, 18, 24, 26, 28 }) do
            n.Media.SetFont(fs, size, "num")
            assert(fs._font[1]:find("SemiBold-" .. size .. ".ttf", 1, true), "its own cut at " .. size)
        end
        n.Media.SetFont(fs, 13, "num")
        e.UIParent:SetScale(768 / 1080 * 0.85)
        n.Media.Refit()
        eq(fs._font[1], n.Media.FONT_STRONG, "11.05 pixels have no cut")
        e.UIParent:SetScale(768 / 1080 * 2)
        n.Media.Refit()
        assert(fs._font[1]:find("SemiBold-26.ttf", 1, true), "13 units on 26 pixels")
        e.UIParent:SetScale(1)
        n.Media.SetFont(fs, 13, "num")
        -- The client knows the file only once a text stood in it (a cold start), or not before its next start (a
        -- /reload after an update): the fitted face stands in, and the file is asked for a few times, no more.
        local known = false
        local function client(text)
            local set = text.SetFont
            text.SetFont = function(self, file, ...)
                if file == n.Media.FONT_LARGE and not known then return false end
                return set(self, file, ...)
            end
            return text
        end
        client(fs)
        local create, probes = e.UIParent.CreateFontString, 0
        e.UIParent.CreateFontString = function(...)
            local probe = client(create(...))
            probes = probes + 1
            probe.GetFont = function(self) return self._font and self._font[1] end
            return probe
        end
        local function due(from)
            local ran = 0
            while e.state.timers[from + ran + 1] do ran = ran + 1; e.state.timers[from + ran].cb() end
            return ran
        end
        local from = #e.state.timers
        n.Media.SetFont(fs, 22, "num")
        eq(fs._font[1], n.Media.FONT_STRONG)
        eq(fs._font[2], 22)
        n.Media.SetFont(fs, 22, "num")
        eq(#e.state.timers - from, 1, "asked for once, not at every refresh")
        e.state.timers[from + 1].cb()
        eq(fs._font[1], n.Media.FONT_STRONG, "still not there")
        known = true
        e.state.timers[from + 2].cb()
        eq(fs._font[1], n.Media.FONT_LARGE, "the text follows once the file is there")
        eq(fs._font[2], 22)
        eq(#e.state.timers - from, 2, "and nothing more is asked")
        eq(probes, 0, "the face has had its unseen text since the addon loaded")
        -- A text given another look meanwhile is left alone, and a file that never comes is not asked for without end.
        known, from = false, #e.state.timers
        n.Media.SetFont(fs, 24, "num")
        n.Media.SetFont(fs, 13, "num")
        assert(due(from) <= 8, "a bounded number of askings")
        eq(fs._font[1], n.Media.FONT_STRONG)
        eq(fs._font[2], 13)
    end)

    test("Headers select the matching pixel grid and keep Inter legible when swapping styles", function()
        local e, n = boot()
        e.UIParent:SetScale(768 / 1080)
        n.HUD.SetShown(true)
        n.HUD.SetMode("micro")
        n.HUD.SetMode("compact")
        local card, micro = n.HUD.View.compact, find(e, "runFs")
        local function rect(tex, x, y, w, h)
            eq(tex:GetTexture(), n.Media.HEADER)
            eq(tex._texCoord[1] * 128, x)
            eq(tex._texCoord[2] * 128, x + w)
            eq(tex._texCoord[3] * 128, y)
            eq(tex._texCoord[4] * 128, y + h)
        end
        rect(card.icon, 24, 1, 26, 26)
        rect(card.title, 2, 75, 60, 14)
        rect(micro.icon, 2, 37, 20, 20)
        eq(card.sub._font[1], n.Media.FONT_TITLE, "FARM is written as COMBAT is in HIVE Combat")
        eq(card.sub._textColor[1], n.UI.COLOR.gold[1])
        eq(card.totalLbl._font[2], 13)
        eq(card.clock._shadow[1], 0)
        eq(card.winBtn.ico:GetWidth(), 16)
        n.db.hud.frameless = true
        n.HUD.Refresh()
        rect(card.icon, 24, 1, 26, 26)
        rect(micro.icon, 2, 37, 20, 20)
        eq(card.clock._shadow[1], 1)
        n.db.hud.scale = 1.5
        n.HUD.Refresh()
        rect(card.icon, 84, 37, 39, 39)
        rect(card.title, 2, 107, 90, 21)
        rect(micro.icon, 52, 37, 30, 30)
        n.db.hud.frameless = false
        n.HUD.Refresh()
        rect(card.icon, 84, 37, 39, 39)
        rect(micro.icon, 52, 37, 30, 30)
        eq(card.clock._shadow[1], 0)
        e.UIParent:SetScale(1.2)
        n.HUD.Refresh()
        eq(card.icon:GetTexture(), n.Media.SIGNET)
        eq(micro.icon:GetTexture(), n.Media.ICON_FRAMELESS, "without a name beside it the horse carries its sack")
        eq(card.title:GetTexture(), n.Media.WORDMARK)
        eq(card.title._texCoord[2], 153 / 256)
    end)

    test("A bag container is never enough for a dungeon best time or a typical-run sample", function()
        for _, mode in ipairs({ "ready", "bag", "loot", "money" }) do
            local e, n = boot({ locale = "enUS" })
            n.Tracker.StartSession()
            visit(e, 209, "Zul'Farrak")
            e.state.now = e.state.now + 40
            e.FireEvent("LOOT_READY", true)
            if mode ~= "ready" then e.FireEvent("LOOT_OPENED", true, true) end
            if mode == "money" then e.FireEvent("CHAT_MSG_MONEY", "You loot 2 Gold.") end
            if mode == "loot" then
                local clam = "|cnIQ1:|Hitem:7973::::::::60:::::::|h[Big-mouth Clam]|h|r"
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clam))
            end
            e.FireEvent("LOOT_CLOSED")
            visit(e)
            eq(#n.db.runHistory, 0, mode)
            eq(n.RunReview.Typical("209"), nil, mode)
        end
    end)

    test("Reentering a played copy keeps the live timer but cannot create a second sample or PB", function()
        local e, n = boot()
        n.Tracker.StartSession()
        run(e, 5, 180)
        eq(n.RunReview.Typical("349").n, 1)
        e.state.now = e.state.now + 10
        visit(e, 349, "Maraudon")
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.now = e.state.now + 45
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 3 Gold.")
        eq(n.Tracker.GetRunState().copper, 80000)
        visit(e)
        eq(#n.Lockouts.GetSlots(), 1)
        eq(#n.db.runHistory, 1)
        eq(n.db.runHistory[1].duration, 225)
        eq(n.db.runHistory[1].copper, 80000)
        eq(n.db.runHistory[1].delta, nil)
        eq(n.RunReview.Typical("349").n, 1)
        eq(n.Tracker.GetStats().gross, 80000)
        run(e, 3, 150)
        eq(n.RunReview.Typical("349").n, 2)
    end)

    test("Clearing a best time keeps the bosses in recent runs without restoring a score", function()
        local e, n = boot()
        n.Tracker.StartSession()
        visit(e, 349, "Maraudon")
        e.FireEvent("BOSS_KILL", 2, "Beta")
        e.FireEvent("BOSS_KILL", 1, "Alpha")
        e.state.now = e.state.now + 150
        visit(e)
        local rec = n.db.runHistory[1]
        eq(n.Routes.Describe(rec), "Alpha, Beta")
        n.Routes.Clear(rec.key)
        eq(n.Routes.Describe(rec), "Alpha, Beta")
        eq(n.Routes.Status(rec), nil)
    end)

    test("Micro shows only the observed cap and recent rows never post on an ordinary click", function()
        local e, n = boot()
        n.Tracker.StartSession()
        n.HUD.SetMode("micro")
        n.HUD.SetShown(true)
        for i = 1, 5 do run(e, i, 150) end
        local micro = find(e, "runFs")
        local _, _, _, wait = n.Lockouts.GetSlots()
        eq(wait, 3000)
        eq(lockTime(micro), "50:00")
        eq(micro.lockCountFs:GetText(), "5/5")
        eq(micro.pips[5]:IsShown(), true)
        e.state.now = e.state.now + 1
        n.HUD.Refresh(true)
        eq(lockTime(micro), "49:59")
        eq(n.Lockouts.StartText(5, 3600 - 750), n.L.LOCKOUTS_FULL_IN:format(n.FormatDuration(3600 - 750)))
        eq(n.Lockouts.StartText(5, 0), n.L.LOCKOUTS_FULL)
        eq(n.Lockouts.StartText(5, nil), n.L.START_DENIED)
        n.Window.Show("session")
        local session = find(e, "slotRows")
        local requested
        n.Tracker.ShareSummary = function(_, _, rec) requested = rec end
        local row = session.pbRows[1]
        row._scripts.OnEnter(row)
        assert(table.concat(e.GameTooltip.lines):find(n.L.RUN_TRASH, 1, true))
        row:Click()
        row._scripts.OnEnter(row)
        assert(table.concat(e.GameTooltip.lines):find(n.L.RUN_NOT_BEST, 1, true))
        eq(requested, nil)
        e.state.shiftDown = true
        session.pbRows[1]:Click()
        eq(requested, n.db.runHistory[1])
        eq(session.pbRows[1].gold:GetText(), "5g 00s")
    end)

    test("Lockout rows restore their spacing after a countdown or refusal, even with a wide font", function()
        for _, mode in ipairs({ "compact", "micro" }) do
            local e, n = boot()
            e.UIParent:SetScale(768 / 1080)
            n.db.hud.frameless, n.db.hud.showResetBtn = true, false
            n.HUD.SetMode(mode)
            n.HUD.SetShown(true)
            n.Lockouts.RecordSlot("Stratholme", 329, e.state.now - 3599)
            for _ = 1, 3 do n.Lockouts.RecordSlot("Stratholme", 329) end
            local micro = mode == "micro"
            local box = micro and find(e, "runFs") or n.HUD.View.compact
            if micro then
                box.lockCountFs.GetUnboundedStringWidth = function() return 33.5 end
            end
            n.SetHudFont("Arial Narrow")
            local function checkFour()
                eq(box.lockCountFs:GetText(), "4/5")
                eq(box.lockCountFs:GetFont(), n.Media.HudFontPath())
                eq(box.lockCountFs._shadow[1], 1)
                eq(box.lockCountFs._textColor[2], n.UI.COLOR.amber[2])
                eq(box.lockMeta:IsShown(), false)
                eq(box.lockGlyph:IsShown(), false)
                eq(box.pips[5].edge:IsVisible(), true)
                eq(box.pips[5]._color[4], 0.65)
                if micro then
                    eq(box.pipBox:GetWidth(), 93)
                    lockPoint(box.pipBox, "RIGHT", box.row2, "RIGHT", -8, 0)
                    lockPoint(box.lockCountFs, "RIGHT", box.pipBox, "RIGHT", 0, 0)
                    lockPoint(box.pips[5], "LEFT", box.pipBox, "LEFT", 44, 0)
                else
                    lockPoint(box.lockCountFs, "LEFT", box.lockBlock, "TOPLEFT", 2, -18)
                    lockPoint(box.pips[5], "LEFT", box.lockBlock, "TOPLEFT", 128, -18)
                end
            end
            checkFour()
            n.Lockouts.RecordSlot("Stratholme", 329)
            eq(lockTime(box), "00:01")
            eq(box.lockGlyph._farmGlyph, "lock")
            eq(box.lockGlyph._vertexColor[2], n.UI.COLOR.emberRim[2])
            eq(box.lockGlyph._farmShade:IsVisible(), true)
            eq(box.pips[5]:GetWidth(), micro and 3 or 8)
            eq(box.pips[5]:GetHeight(), 4)
            if micro then
                lockPoint(box.pipBox, "LEFT", box.row2, "LEFT", 8, 0)
                lockPoint(box.lockCountFs, "CENTER", box.pipBox, "RIGHT", -12, 4)
                lockPoint(box.pips[5], "LEFT", box.pipBox, "RIGHT", -3, -7)
            else
                lockPoint(box.lockCountFs, "CENTER", box.lockBlock, "TOPLEFT", 137, -13)
                lockPoint(box.pips[5], "LEFT", box.lockBlock, "TOPLEFT", 156, -26)
            end
            e.state.now = e.state.now + 1
            n.HUD.Refresh(true)
            eq(box.lockClock:IsVisible(), false)
            eq(box.lockGlyph._farmShade:IsVisible(), false)
            checkFour()
            n.db.entryDeniedUntil = e.state.now + 1
            n.HUD.Refresh(true)
            eq(box.lockMeta:IsVisible(), true)
            eq(box.pips[5]:IsVisible(), false)
            e.state.now = e.state.now + 1
            n.HUD.Refresh(true)
            checkFour()
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Lockout digits hold their positions and only changed digits repaint", function()
        for _, mode in ipairs({ "compact", "micro" }) do
            local e, n = boot({ locale = "deDE" })
            n.db.hud.frameless = true
            n.HUD.SetMode(mode)
            n.HUD.SetShown(true)
            for _ = 1, 4 do n.Lockouts.RecordSlot("Zul'Farrak", 209) end
            local box = mode == "compact" and n.HUD.View.compact or find(e, "runFs")
            local width = box:GetWidth()
            n.Lockouts.RecordSlot("Zul'Farrak", 209)
            eq(lockTime(box), "60:00")
            eq(box:GetWidth(), width)
            eq(box.lockClock.estimate._shadow[1], 1)
            eq(box.lockGlyph._farmShade:IsVisible(), true)
            eq(box.pips[5].edge:IsVisible(), true)
            local writes, anchors = 0, {}
            for i, digit in ipairs(box.lockClock.digits) do
                eq(digit._font[2], mode == "micro" and 14 or 18)
                eq(digit._shadow[1], 1)
                anchors[i] = digit._points[1]
                local write = digit.SetText
                digit.SetText = function(self, text)
                    writes = writes + 1
                    write(self, text)
                end
            end
            e.state.now = e.state.now + 1
            n.HUD.Refresh(true)
            eq(lockTime(box), "59:59")
            eq(writes, 4)
            e.state.now = e.state.now + 1
            n.HUD.Refresh(true)
            n.HUD.Refresh()
            eq(lockTime(box), "59:58")
            eq(writes, 5)
            for i, digit in ipairs(box.lockClock.digits) do eq(digit._points[1], anchors[i]) end
            n.SetHudFont("Arial Narrow")
            eq(lockTime(box), "59:58")
            for _, digit in ipairs(box.lockClock.digits) do eq(digit:GetFont(), n.Media.HudFontPath()) end
            e.state.now = e.state.now + 3597
            n.HUD.Refresh(true)
            eq(lockTime(box), "00:01")
            eq(box:GetWidth(), width)
            n.db.hud.frameless = false
            n.db.hud.lockoutDisplay = "always"
            e.state.now = e.state.now + 1
            n.HUD.Refresh(true)
            eq(box.lockClock:IsVisible(), false)
            eq(box.lockMeta:IsShown(), false)
            eq(box.lockGlyph:IsShown(), false)
            eq(box.lockGlyph._farmShade:IsVisible(), false)
            eq(box.lockCountFs._shadow[1], 0)
            eq(box.lockCountFs:GetFont(), n.Media.HudFontPath())
            eq(box.pips[5].edge:IsVisible(), false)
            eq(box.lockCountFs:GetText(), "0/5")
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Capped lockouts label the next free slot as an estimate in every language", function()
        for locale, pattern in pairs({ enUS = "free in ~%s", deDE = "frei in ca. %s", koKR = "약 %s 후 해제" }) do
            local e, n = boot({ locale = locale })
            n.HUD.SetShown(true)
            n.HUD.SetMode("compact")
            n.Window.Show("session")
            for i = 1, 5 do
                n.Lockouts.RecordSlot("Zul'Farrak", 209, e.state.now - (3600 - (1076 + (i - 1) * 600)))
            end
            n.HUD.Refresh()
            n.Window.Refresh()
            local hud = find(e, "lockMeta")
            local session = find(e, "slotRows")
            local expected1 = pattern:format("17:56")
            local expected2 = pattern:format("17:55")
            eq(lockTime(hud), "17:56")
            eq(hud.lockClock.estimate:GetText(), locale == "koKR" and "약" or "~")
            eq(hud.lockMeta:IsShown(), false)
            eq(hud.lockGlyph._farmGlyph, "lock")
            eq(hud.lockCountFs:GetText(), "5/5")
            eq(hud.pips[5]._color[2], n.UI.COLOR.emberRim[2])
            eq(session.lockCount:GetText(), expected1)
            n.Lockouts.ShowLockoutTooltip(hud)
            assert(table.concat(e.GameTooltip.lines):find(expected1, 1, true))
            e.state.now = e.state.now + 1
            n.HUD.Refresh(true, e.state.now)
            n.Window.Refresh(true, e.state.now)
            eq(lockTime(hud), "17:55")
            eq(session.lockCount:GetText(), expected2)
            n.HUD.SetMode("micro")
            local micro = find(e, "runFs")
            eq(lockTime(micro), "17:55")
            eq(micro.lockClock.estimate:GetText(), hud.lockClock.estimate:GetText())
            -- A refusal takes priority even when the displayed count stays 5/5.
            n.db.entryDeniedUntil = e.state.now + 1800
            n.HUD.Refresh(true)
            eq(micro.lockMeta:GetText(), n.L.DENIED_BRIEF)
            eq(micro.lockClock:IsVisible(), false)
            n.HUD.SetMode("compact")
            eq(hud.lockMeta:GetText(), n.L.START_DENIED)
            eq(hud.lockMeta:IsVisible(), true)
            eq(hud.lockClock:IsVisible(), false)
            eq(hud.lockGlyph:IsVisible(), false)
            eq(hud.pips[1]:IsVisible(), false)
            n.db.entryDeniedUntil = nil
            n.HUD.Refresh(true)
            eq(lockTime(hud), "17:55")
            eq(hud.pips[5]:IsVisible(), true)
        end
    end)

    test("Stats ranks a drop at sixty seconds and breaks exact hourly ties like the full view", function()
        for _, mode in ipairs({ "gph", "safeGph" }) do
            for _, firstMinute in ipairs({ true, false }) do
                local e, n = boot({ locale = "deDE" })
                n.Tracker.StartSession()
                run(e, 12, 144, 209, "Zul'Farrak") -- 300g/h
                e.state.zoneName = "Feralas"
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                n.Tracker.StartSession()
                e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 6 Gold.")
                e.state.now = e.state.now + (firstMinute and 59 or 71)
                n.Window.Show("stats")
                local stats = find(e, "clearBtn")
                stats.sortSeg.buttons[2]:Click()
                if mode == "safeGph" then stats.spotBasis:Click() end
                eq(stats.rows[1]._zone.name, firstMinute and "Zul'Farrak" or "Feralas")
                if firstMinute then eq(stats.rows[2].gph:GetText(), "--") end
                e.state.now = e.state.now + 1 -- 360g/h or 300g/h
                for _, t in ipairs(e.state.tickers) do t.cb() end
                local zones = n.Tracker.GetLifetimeStats(nil, false, mode).zones
                eq(zones[1].name, firstMinute and "Feralas" or "Zul'Farrak")
                eq(stats.rows[1]._zone.name, zones[1].name, mode .. " / first minute " .. tostring(firstMinute))
                eq(stats.rows[2]._zone.name, zones[2].name)
                eq(stats.rows[1].gph:GetText(), n.FormatGPH(zones[1][mode]) .. n.L.GPH_UNIT_SHORT)
            end
        end
    end)

    test("Stable ticks share the location check, never the subsequent reset click", function()
        local e, n = boot()
        local reads, get = 0, e.IsInInstance
        e.IsInInstance = function() reads = reads + 1; return get() end
        local function tick()
            reads = 0
            e.state.now = e.state.now + 1
            for _, timer in ipairs(e.state.tickers) do timer.cb() end
            return reads
        end
        eq(tick(), 0, "no location checks while idle")
        n.Tracker.StartSession()
        eq(tick(), 1)
        e.state.inInstance, e.state.instanceType = true, "party"
        eq(n.Lockouts.TriggerReset(true), false)
        eq(e.state.resetCalls, 0)
        visit(e, 209, "Zul'Farrak")
        eq(tick(), 1)
    end)

    test("Active 1s ticks update HUD, Session, Stats, Prices and Minimap live without calling heavy snapshots", function()
        local e, n = boot({ locale = "deDE" })
        local function tick(steps)
            for _ = 1, (steps or 1) do
                e.state.now = e.state.now + 1
                for _, timer in ipairs(e.state.tickers) do timer.cb() end
            end
        end
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        for i = 1, 80 do
            local name, id = "Beute " .. i, 35000 + i
            local l = ("|cffffffff|Hitem:%d::::::::60:::::::|h[%s]|h|r"):format(id, name)
            e.state.items[id] = { name = name, link = l, quality = 1, icon = 132892,
                sellPrice = 200 + i * 10, bindType = 0, classID = 7 }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(l))
        end
        local compact = find(e, "runBlock")
        local miniBtn = e.HIVEFarmMinimapBtn
        -- Prime ticks past the 60s GPH ramp so every second changes both clock and GPH.
        tick(58)
        n.Window.Show("session")
        local sess = find(e, "slotRows")
        n.Window.Show("stats")
        local statsPage = find(e, "clearBtn")
        n.Window.Show("prices")
        n.Window.Show("session")
        tick(1) -- t=59 (still in 60s ramp)

        local origStats = n.Tracker.GetStats
        local origSort = n.Tracker.GetSortedItems
        local origLife = n.Tracker.GetLifetimeStats
        local origOverlay = n.Disenchant.SyncSecureOverlay
        local function guardOn()
            n.Tracker.GetStats = function() error("steady tick called GetStats") end
            n.Tracker.GetSortedItems = function() error("steady tick called GetSortedItems") end
            n.Tracker.GetLifetimeStats = function() error("steady tick called GetLifetimeStats") end
            n.Disenchant.SyncSecureOverlay = function() error("steady tick called SyncSecureOverlay") end
        end
        local function guardOff()
            n.Tracker.GetStats = origStats
            n.Tracker.GetSortedItems = origSort
            n.Tracker.GetLifetimeStats = origLife
            n.Disenchant.SyncSecureOverlay = origOverlay
        end

        guardOn()
        tick(5) -- t=64: crosses 60s ramp while Session is active
        eq(compact.clock:GetText(), "00:01:04", "compact clock updated live on fast path")
        eq(sess.kpis[4].val:GetText(), "00:01:04", "session KPI 4 clock updated live")
        guardOff()
        local expectGph = n.FormatGPH(n.Tracker.GetStats().gph)
        eq(compact.gph:GetText(), expectGph, "compact GPH matches exact live rate after 60s ramp")
        eq(sess.kpis[1]:GetText(), expectGph, "session KPI 1 GPH matches exact live rate")

        -- Stats tab steady ticks update KPI 4, active zone gph and r._zone hover data without GetLifetimeStats.
        n.Window.Show("stats")
        guardOn()
        tick(6) -- t=70
        eq(statsPage.kpis[4].val:GetText(), "00:01:10", "stats KPI 4 elapsed updated live")
        eq(statsPage.rows[1]._zone.elapsed, 70, "stats active row tooltip data kept live")
        guardOff()
        local liveSnap = n.Tracker.GetLifetimeStats()
        eq(statsPage.rows[1].gph:GetText(), n.FormatGPH(liveSnap.zones[1].gph) .. n.L.GPH_UNIT_SHORT, "stats row GPH matches full snapshot")

        -- Prices tab steady ticks update the live status pill without heavy queries.
        n.Window.Show("prices")
        guardOn()
        tick(5) -- t=75
        guardOff()
        local pillText = find(e, "shareBtn").statusPill.fs:GetText()
        assert(pillText:find(n.FormatGPH(n.Tracker.GetStats().gph), 1, true), "status pill GPH stayed live on Prices tab")

        -- Minimap status dot transitions without calling Tracker.GetStats.
        if miniBtn then
            n.Tracker.GetStats = function() error("minimap dot called GetStats") end
            n.Tracker.PauseSession()
            eq(miniBtn._dotState, "paused", "minimap dot switched to paused")
            n.Tracker.StartSession()
            eq(miniBtn._dotState, "running", "minimap dot switched back to running")
            n.Tracker.GetStats = origStats
        end
    end)

    test("1s tick fast paths handle lockout expiry, run timer buckets, PB delta, Stats sort inversion, recap expiry and hover", function()
        local e, n = boot()
        local function tick(steps)
            for _ = 1, (steps or 1) do
                e.state.now = e.state.now + 1
                for _, timer in ipairs(e.state.tickers) do timer.cb() end
            end
        end
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        local compact = find(e, "runBlock")

        -- 1. Establish a Maraudon PB of 3602s and a second spot (Zul'Farrak) for Stats sort inversion.
        run(e, 10, 3602, 349, "Maraudon")
        -- Recap is visible right after run finish and expires cleanly at 60s via 1s tick.
        eq(compact.runBlock:IsShown(), true, "recap row visible after run finish")
        e.state.now = e.state.now + 59
        tick(1)
        eq(compact.runBlock:IsShown(), false, "recap row hides automatically on 60s expiry tick")

        -- 2. Enter Maraudon for active run timer crossing 59:59 -> 01:00:00 and PB delta -0:01 -> 0:00 -> +0:01.
        e.FireEvent("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
        visit(e, 349, "Maraudon")
        e.FireEvent("LOOT_OPENED", true, false)
        e.state.now = e.state.now + 3598
        n.HUD.Refresh()
        tick(1) -- 3599s (59:59)
        eq(compact.runTime:GetText(), "59:59")
        tick(1) -- 3600s (01:00:00 bucket transition!)
        eq(compact.runTime:GetText(), "01:00:00", "run timer switches cleanly into HH:MM:SS width bucket")
        tick(1) -- 3601s (-0:01)
        eq(compact.runDelta:GetText(), "-0:01")
        tick(1) -- 3602s (0:00)
        eq(compact.runDelta:GetText(), "0:00")
        tick(1) -- 3603s (+0:01)
        eq(compact.runDelta:GetText(), "+0:01", "PB delta flips cleanly from ahead to behind")

        -- 3. Hover preservation on ActionButton across 1s ticks + newBtn confirm timeout expiry.
        compact.playBtn._scripts.OnEnter(compact.playBtn)
        eq(compact.playBtn._hovered, true)
        tick(1)
        eq(compact.playBtn._hovered, true, "button hover state preserved across ticks")
        compact.newBtn:Click()
        eq(compact.newBtn.label:GetText(), n.L.BTN_CONFIRM)
        e.state.now = e.state.now + 4
        tick(1)
        eq(compact.newBtn.label:GetText(), n.L.BTN_NEW_SHORT, "newBtn confirm expires cleanly on tick")

        -- 4. Lockout countdown ticking + exact-second expiration + leader flip unlocking resetBtn in Session tab.
        visit(e) -- leave Maraudon -> 1 active lockout slot
        e.state.inGroup, e.state.isLeader = true, false
        n.Window.Show("session")
        local sess = find(e, "slotRows")
        eq(sess.resetBtn._disabled, true, "non-leader cannot reset")
        e.state.isLeader = true
        tick(1)
        eq(sess.resetBtn._disabled, false, "leader flip unlocks resetBtn on tick")
        local timerBefore = sess.slotRows[1].timer:GetText()
        tick(1)
        assert(sess.slotRows[1].timer:GetText() ~= timerBefore, "Session lockout countdown ticks live")
        e.state.now = e.state.now + 3600
        tick(1)
        eq(#n.Lockouts.GetSlots(), 0, "lockout expired cleanly")
        eq(sess.visitsEmpty:IsShown(), true, "Session switches back to empty state on lockout expiry tick")

        -- 5. Stats tab sorted by GPH re-sorts automatically when live active zone drops below 2nd spot.
        n.Tracker.ResetLifetime()
        n.Tracker.ResetSession(true)
        -- Spot A (Zul'Farrak): 10g in 60s -> 600g/h
        run(e, 10, 60, 209, "Zul'Farrak")
        -- Active Spot B (Open World): 12g in 60s -> 720g/h initially (#1), then at 80s -> 540g/h (< 600g/h -> #2!).
        e.state.zoneName = "Feralas"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 12 Gold.")
        e.state.now = e.state.now + 60
        n.Window.Show("stats")
        local statsPage = find(e, "clearBtn")
        statsPage.sortSeg.buttons[2]:Click()
        eq(statsPage.rows[1]._zone.name, "Feralas", "active spot starts #1 by GPH")
        eq(statsPage.rows[2]._zone.name, "Zul'Farrak", "second spot starts #2 by GPH")
        e.state.now = e.state.now + 19
        tick(1) -- Feralas elapsed = 80s -> 540g/h < 600g/h
        eq(statsPage.rows[1]._zone.name, "Zul'Farrak", "Stats automatically re-sorts on live GPH inversion")
        eq(statsPage.rows[2]._zone.name, "Feralas", "active spot drops to #2 after GPH inversion")
    end)

    test("Prices tab Demonic Rune toggle and gold/loot tooltips reflect Dark Rune proxy valuation in DE and EN", function()
        for _, loc in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = loc })
            local demonicLink = "|cffffffff|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r"
            local darkLink = "|cffffffff|Hitem:20520::::::::60:::::::|h[Dark Rune]|h|r"
            e.state.items[12662] = {
                id = 12662, name = loc == "deDE" and "Dämonische Rune" or "Demonic Rune", link = demonicLink,
                quality = 1, sellPrice = 0, classID = 0, subClassID = 0, bindType = 1,
            }
            e.state.items[20520] = {
                id = 20520, name = loc == "deDE" and "Dunkle Rune" or "Dark Rune", link = darkLink,
                quality = 1, sellPrice = 0, classID = 0, subClassID = 0, bindType = 0,
            }
            e.Auctionator = {
                API = {
                    v1 = {
                        GetAuctionPriceByItemLink = function(_, link) if link == darkLink then return 90000 end end,
                        GetAuctionPriceByItemID = function(_, id) if id == 20520 then return 90000 end end,
                        GetAuctionAgeByItemLink = function() return 0 end,
                        GetAuctionAgeByItemID = function() return 0 end,
                    },
                },
            }
            n.Prices.InvalidateCache()
            n.HUD.SetShown(true)
            n.Window.ShowItemRules()
            local pricesPage = find(e, "tDemonicRune")
            assert(pricesPage and pricesPage.tDemonicRune, loc .. ": the item rules hold the Demonic Rune switch")
            eq(n.db.prices.demonicRuneAsDarkRune, false, loc .. ": toggle starts OFF")

            -- Start session, loot gold + 4x Demonic Rune while toggle is OFF -> no rune note in tooltips.
            n.Tracker.StartSession()
            e.FireEvent("CHAT_MSG_MONEY", loc == "deDE" and "Ihr plündert 5 Gold." or "You loot 5 Gold")
            e.FireEvent("CHAT_MSG_LOOT", loc == "deDE"
                and ("Ihr erhaltet Beute: " .. demonicLink .. " x4.")
                or ("You receive loot: " .. demonicLink .. "x4."))

            local compact = find(e, "gphBlock")
            compact.gphBlock._scripts.OnEnter(compact.gphBlock)
            local hudOffTip = table.concat(e.GameTooltip.lines, "\n")
            local expectedIncl = n.L.TIP_DEMONIC_RUNE_INCL:format(4)
            assert(not hudOffTip:find(expectedIncl, 1, true), loc .. ": HUD tooltip omits rune breakdown when OFF")

            -- Click the UI toggle ON -> live revalues runes and shows breakdown across HUD, KPIs, status pill and loot row.
            pricesPage.tDemonicRune:Click()
            eq(n.db.prices.demonicRuneAsDarkRune, true, loc .. ": clicking toggle enables proxy valuation")

            compact.gphBlock._scripts.OnEnter(compact.gphBlock)
            local hudOnTip = table.concat(e.GameTooltip.lines, "\n")
            assert(hudOnTip:find(expectedIncl, 1, true), loc .. ": HUD tooltip shows Demonic Rune inclusion")
            assert(hudOnTip:find("36g", 1, true), loc .. ": HUD tooltip shows 36g Demonic Rune value")

            -- Status pill tooltip on non-session tab also mentions Demonic Runes.
            local win = find(e, "statusPill")
            win.statusPill._scripts.OnEnter(win.statusPill)
            local pillTip = table.concat(e.GameTooltip.lines, "\n")
            assert(pillTip:find(expectedIncl, 1, true), loc .. ": status pill tooltip shows Demonic Rune inclusion")

            -- Session tab KPIs: KPI 1 (GPH) and KPI 2 (Session value) include Demonic Runes; KPI 3 (Safe) does not.
            n.Window.Show("session")
            local sessPage = find(e, "slotRows")
            sessPage.kpis[1]._scripts.OnEnter(sessPage.kpis[1])
            assert(table.concat(e.GameTooltip.lines, "\n"):find(expectedIncl, 1, true),
                loc .. ": KPI 1 (GPH) tooltip shows Demonic Rune inclusion")
            sessPage.kpis[2]._scripts.OnEnter(sessPage.kpis[2])
            assert(table.concat(e.GameTooltip.lines, "\n"):find(expectedIncl, 1, true),
                loc .. ": KPI 2 (Session value) tooltip shows Demonic Rune inclusion")
            sessPage.kpis[3]._scripts.OnEnter(sessPage.kpis[3])
            assert(not table.concat(e.GameTooltip.lines, "\n"):find(expectedIncl, 1, true),
                loc .. ": KPI 3 (Safe gold) tooltip excludes Demonic Rune estimate")

            -- Loot row tooltip names Dark Rune + source and explains no-5%-cut proxy valuation.
            sessPage.lootRows[1]:ShowLootTip()
            local lootTip = table.concat(e.GameTooltip.lines, "\n")
            assert(lootTip:find(n.L.DARK_RUNE_NAME, 1, true), loc .. ": loot tooltip names Dark Rune")
            assert(lootTip:find(n.L.TIP_DEMONIC_RUNE_PROXY, 1, true), loc .. ": loot tooltip explains proxy rule")
        end
    end)

    test("The divider takes the session state and leaves the translucent tile clear", function()
        local e, n = boot({ locale = "enUS", now = 1700760000 })
        n.db.hud.bgAlpha = 0.85
        n.HUD.SetShown(true)
        n.HUD.SetMode("compact")
        local tile, C = find(e, "runBlock"), n.UI.COLOR
        local function line(color, alpha)
            local v = tile.stateLine._vertexColor
            for i = 1, 3 do eq(v[i], color[i]) end
            eq(v[4], alpha)
        end
        line(C.edge2, 0)
        n.Tracker.StartSession()
        line(C.ok, 0.9)
        e.FireEvent("CHAT_MSG_MONEY", "You loot 10 Gold.")
        e.state.now = e.state.now + 60
        n.Tracker.PauseSession()
        line(C.amber, 0.9)
        n.Tracker.StartSession()
        line(C.ok, 0.9)
        eq(tile.stateLine:IsShown(), true)
        n.db.hud.frameless = true
        n.Emit("HUD_CHANGED")
        eq(tile.stateLine:IsShown(), false, "no line without a frame")
        n.db.hud.frameless = false
        n.Emit("HUD_CHANGED")
        eq(tile.stateLine:IsShown(), true)
    end)

    test("Symbols use the drawing for their exact pixels and refit after a scale change", function()
        local e, n = boot()
        e.UIParent:SetScale(768 / 1080)
        local tex = e.CreateFrame("Frame", nil, e.UIParent):CreateTexture()
        -- Positions from locate() in tools/pixel_icons.py, which lays out the sheet.
        for _, c in ipairs({ { "bag", 10, 0, 34 }, { "pause", 12, 247, 57 }, { "trophy", 13, 434, 70 }, { "disc", 7, 264, 7 }, { "chart", 18, 19, 201 }, { "disc", 23, 288, 435 },
            { "bell", 10, 0, 488 }, { "bell", 14, 50, 488 }, { "volume", 14, 306, 488 }, { "volume", 23, 477, 488 } }) do
            local size = c[2]
            tex:SetSize(size, size)
            n.Media.SetIcon(tex, c[1])
            eq(tex:GetTexture(), n.Media.GLYPHS)
            for i, v in ipairs({ c[3], c[3] + size, c[4], c[4] + size }) do eq(tex._texCoord[i] * 512, v, c[1] .. size) end
        end
        tex:SetSize(16, 16)
        n.Media.SetIcon(tex, "chevron-right")
        local left, right = tex._texCoord[1], tex._texCoord[2]
        n.Media.MirrorIcon(tex)
        eq(tex._texCoord[1], right)
        eq(tex._texCoord[2], left)
        tex._farmMirror = nil
        n.Media.SetIcon(tex, "gear")
        local x = tex._texCoord[2] - tex._texCoord[1]
        eq(x * 512, 16)
        e.UIParent:SetScale(768 / 1080 * 1.25)
        n.Media.RefitIcons()
        eq((tex._texCoord[2] - tex._texCoord[1]) * 512, 20)
        e.UIParent:SetScale(768 / 1080 * 0.85)
        n.Media.RefitIcons()
        eq(math.floor(tex:GetWidth() * 0.85 * 1000 + 0.5), 14000, "16 units at 85 % cover 14 whole pixels")
        tex:SetSize(16, 16)
        n.Media.FitIcon(tex)
        eq(math.floor(tex:GetWidth() * 0.85 * 1000 + 0.5), 14000, "also after its owner sets the same size again")
        e.UIParent:SetScale(768 / 1080 * 2)
        n.Media.RefitIcons()
        eq(tex:GetWidth(), 16, "and it finds back to its own size")
        eq(tex:GetTexture(), n.Media.Icon("gear"), "larger symbols scale the artwork")
        eq(tex._texCoord[2], 1)
        -- A client that started before the sheet existed has to keep the old symbols.
        tex:SetSize(6, 6)
        local set = tex.SetTexture
        tex.SetTexture = function(self, path) if path == n.Media.GLYPHS then return false end; return set(self, path) end
        n.Media.SetIcon(tex, "disc")
        eq(tex:GetTexture(), n.Media.CIRCLE)
    end)

    test("Enchanter-only switches stay hidden for other professions and merchant review toggles groups", function()
        for _, ench in ipairs({ false, true }) do
            local e, n = boot({ locale = "deDE", enchanter = ench })
            n.Window.Show("hud")
            local hudPage = find(e, "moreBtn")
            hudPage.moreBtn:Click()
            eq(hudPage.partToggles[6]:IsShown(), ench, "disenchant HUD toggle follows profession")
            eq(hudPage.moreBtn.fs:GetText(), n.L.OPT_MORE_HUD:format(ench and 6 or 5))
            n.Window.Show("prices")
            local pricesPage = find(e, "advBtn")
            pricesPage.advBtn:Click()
            eq(pricesPage.tBoP:IsShown(), ench, "BoP disenchant toggle follows profession")
            eq(pricesPage.advBtn.fs:GetText(), n.L.OPT_ADVANCED:format(ench and 4 or 3))
        end

        local e, n = boot({ locale = "deDE", enchanter = false })
        local l1 = "|cff1eff00|Hitem:40001::::::::60:::::::|h[Grüne Stiefel]|h|r"
        local l2 = "|cff1eff00|Hitem:40002::::::::60:::::::|h[Grüne Armschienen]|h|r"
        e.state.items[40001] = { id = 40001, name = "Grüne Stiefel", link = l1, quality = 2, sellPrice = 3000, bindType = 2, classID = 4 }
        e.state.items[40002] = { id = 40002, name = "Grüne Armschienen", link = l2, quality = 2, sellPrice = 2000, bindType = 2, classID = 4 }
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. l1 .. ".")
        e.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. l2 .. ".")
        e.state.bags[0].items[1] = { itemID = 40001, stackCount = 1, hyperlink = l1 }
        e.state.bags[0].items[2] = { itemID = 40002, stackCount = 1, hyperlink = l2 }
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")
        local btn = e.HIVEFarmMerchantSellBtn
        assert(btn and btn:IsShown())
        btn:Click()
        local review = e.HIVEFarmMerchantReview
        assert(review and review:IsShown())
        eq(review.apply._style, "gold", "Add to offer uses calm gold style")
        local allBtn, firstRow
        for _, row in ipairs(review.rows or {}) do
            if row:IsShown() and row.groupAll and row.groupAll:IsShown() then
                allBtn, firstRow = row.groupAll, row
                break
            end
        end
        assert(allBtn, "group All/None toggle button visible")
        eq(allBtn.fs:GetText(), n.L.MERCHANT_ALL)
        allBtn:Click()
        eq(allBtn.fs:GetText(), n.L.MERCHANT_NONE)
        eq(review.total:GetText(), "+50s", "header total carries + prefix")
        firstRow:Click()
        eq(allBtn.fs:GetText(), n.L.MERCHANT_ALL, "unchecking one item switches group toggle back to All")
        allBtn:Click()
        eq(allBtn.fs:GetText(), n.L.MERCHANT_NONE)
        allBtn:Click()
        eq(allBtn.fs:GetText(), n.L.MERCHANT_ALL)
        eq(review.total:GetText(), "0g")
        review:Hide()
    end)

    test("Custom drop alert threshold edits, validates, triggers alerts and respects combat", function()
        local e, n = boot({ locale = "enUS" })
        local cfg = n.db.hud
        eq(cfg.dropAlertGold, 20)
        n.Window.Show("hud")
        local p = find(e, "dropInput")
        local eb = p.dropInput
        eq(eb:GetText(), "20")
        eq(eb:HasFocus(), false, "opening Options never steals movement keys")

        -- Enter 4g and confirm with Enter
        eb:SetFocus()
        eq(eb:HasFocus(), true)
        eb:SetText("4")
        eb._scripts.OnEnterPressed(eb)
        eq(eb:HasFocus(), false)
        eq(cfg.dropAlertGold, 4, "custom 4g threshold saved on Enter")
        eq(eb:GetText(), "4")

        -- Verify actual big-drop trigger boundary at 4g (3g 99s 99c silent, 4g triggers)
        local alerts = {}
        n.On("BIG_DROP", function(d) alerts[#alerts + 1] = d end)
        n.TrackerState.maybeEmitBigDrop("Below", 2, 134400, 1, 39999, "ATR")
        eq(#alerts, 0, "below 4g stays silent")
        n.TrackerState.maybeEmitBigDrop("Exact 4g", 3, 134400, 1, 40000, "ATR")
        eq(#alerts, 1, "4g exactly triggers alert")
        eq(alerts[1].totalValue, 40000)

        -- Outside click saves; Escape discards
        eb:SetFocus()
        eb:SetText("35")
        e.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        eq(eb:HasFocus(), false)
        eq(cfg.dropAlertGold, 35, "outside click commits custom threshold")

        eb:SetFocus()
        eb:SetText("999")
        eb._scripts.OnEscapePressed(eb)
        eq(cfg.dropAlertGold, 35, "Escape discards draft")
        eq(eb:GetText(), "35")

        -- Empty or 0 restores previous value; >10000 clamps to 10000
        eb:SetFocus()
        eb:SetText("")
        eb._scripts.OnEnterPressed(eb)
        eq(cfg.dropAlertGold, 35, "empty input keeps previous threshold")
        eq(eb:GetText(), "35")

        eb:SetFocus()
        eb:SetText("0")
        eb._scripts.OnEnterPressed(eb)
        eq(cfg.dropAlertGold, 35, "zero keeps previous threshold")

        eb:SetFocus()
        eb:SetText("99999")
        eb._scripts.OnEnterPressed(eb)
        eq(cfg.dropAlertGold, 10000, "clamps at 10,000g upper bound")
        eq(eb:GetText(), "10000")

        -- Combat discards unsaved draft and disables the field until combat ends
        eb:SetFocus()
        eb:SetText("12")
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(eb:HasFocus(), false, "combat clears focus")
        eq(eb:IsEnabled(), false, "combat disables threshold input")
        eq(cfg.dropAlertGold, 10000, "combat discards unsaved draft")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(eb:IsEnabled(), true, "input re-enables after combat")
    end)

    test("HUD font picker switches HUD and toast fonts, supports LibSharedMedia and keeps window readable", function()
        local lsmFonts = {
            ["Arial Narrow"] = "Fonts\\ARIALN.TTF",
            ["Expressway"] = "Interface\\AddOns\\SharedMedia\\fonts\\Expressway.ttf",
            ["Roboto"] = "Interface\\AddOns\\SharedMedia\\fonts\\Roboto.ttf",
        }
        for i = 1, 8 do
            lsmFonts[("Custom Font %02d"):format(i)] = ("Interface\\AddOns\\SharedMedia\\fonts\\Custom%02d.ttf"):format(i)
        end
        local lsmCallbacks = {}
        local fakeLSM = {
            List = function(_, kind)
                if kind ~= "font" then return {} end
                local out = {}
                for k in pairs(lsmFonts) do out[#out + 1] = k end
                table.sort(out)
                return out
            end,
            HashTable = function(_, kind)
                return kind == "font" and lsmFonts or {}
            end,
            Fetch = function(_, kind, name)
                if kind ~= "font" then return nil end
                -- Simulate an active global LSM override to prove HashTable keeps explicit choices intact
                return lsmFonts.Roboto or lsmFonts[name]
            end,
            RegisterCallback = function(target, eventName, fn)
                lsmCallbacks[#lsmCallbacks + 1] = { target = target, event = eventName, fn = fn }
            end,
        }

        local e, n = boot({
            locale = "enUS",
            enchanter = true,
            globals = {
                LibStub = function(name, silent)
                    assert(silent, "silent LibStub lookup")
                    if name == "LibSharedMedia-3.0" then return fakeLSM end
                end,
            },
        })

        n.HUD.SetShown(true)
        n.HUD.SetMode("compact")
        n.HUD.ShowDropAlert({ name = "Destiny", quality = 4, icon = 134400, qty = 1, totalValue = 400000, source = "ATR" })
        n.Window.Show("hud")
        local p = find(e, "fontBtn")
        local hudCompact = n.HUD.View.compact
        local deHudBtn = e.HIVEFarmHUDDisenchantBtn
        local toast = e.HIVEFarmDropToast

        -- Default uses HIVE Inter
        eq(n.db.hud.font, "")
        eq(p.fontBtn.fs:GetText(), n.L.FONT_DEFAULT)
        assert(hudCompact.gph:GetFont():find("Inter", 1, true), "default HUD uses Inter")
        assert(hudCompact.sub:GetFont():find("BigShoulders", 1, true), "brand FARM wordmark uses BigShoulders")

        -- Open font dropdown, verify Escape closes only the dropdown, scroll through >8 fonts, and select Expressway (from LSM)
        p.fontBtn:Click()
        local menu = e.HIVEFarmFontMenu
        assert(menu and menu:IsShown(), "font menu opens")
        local hasMenuEsc, hasWinEsc = false, false
        for _, name in ipairs(e.UISpecialFrames) do
            if name == "HIVEFarmFontMenu" then hasMenuEsc = true end
            if name == "HIVEFarmWindow" then hasWinEsc = true end
        end
        eq(hasMenuEsc, true, "open font menu takes the Escape slot")
        eq(hasWinEsc, false, "main window yields Escape while font menu is open")
        eq(menu.track:IsShown(), true, "scrollbar appears when >8 fonts")
        local firstOffset = menu._offset
        menu._scripts.OnMouseWheel(menu, -1)
        assert(menu._offset > firstOffset, "wheel scrolls down through LSM fonts")

        -- Find and click Expressway
        local clicked
        for step = 0, 10 do
            menu._offset = step
            menu._scripts.OnMouseWheel(menu, 0)
            for _, row in ipairs(menu.rows) do
                if row:IsShown() and row._key == "Expressway" then
                    eq(row.fs:GetFont(), lsmFonts.Expressway, "picker row previews its own font")
                    row:Click()
                    clicked = true
                    break
                end
            end
            if clicked then break end
        end
        assert(clicked, "Expressway font found and selected")
        eq(menu:IsShown(), false, "selecting a font closes the menu")
        local restoredWinEsc = false
        for _, name in ipairs(e.UISpecialFrames) do
            if name == "HIVEFarmWindow" then restoredWinEsc = true end
            assert(name ~= "HIVEFarmFontMenu", "closed font menu releases Escape slot")
        end
        eq(restoredWinEsc, true, "main window regains Escape slot after font menu closes")
        eq(n.db.hud.font, "Expressway")
        eq(p.fontBtn.fs:GetText(), "Expressway")

        -- HUD, secure HUD overlay, micro bar, and drop toast all switched; brand sub & Options window stay on HIVE fonts
        eq(hudCompact.gph:GetFont(), lsmFonts.Expressway, "compact GPH uses custom font")
        eq(hudCompact.playBtn.label:GetFont(), lsmFonts.Expressway, "HUD button uses custom font")
        eq(hudCompact.sub:GetFont(), n.Media.FONT_TITLE, "brand FARM keeps title font")
        eq(deHudBtn.label:GetFont(), lsmFonts.Expressway, "HUD secure action overlay uses custom font")
        eq(toast.name:GetFont(), lsmFonts.Expressway, "drop toast uses custom font")
        assert(p.fontBtn.fs:GetFont():find("Inter", 1, true), "Options window stays on HIVE Inter")

        n.HUD.SetMode("micro")
        local micro = find(e, "runFs")
        eq(micro.gph:GetFont(), lsmFonts.Expressway, "micro bar uses custom font")

        -- Missing font keeps saved preference, falls back cleanly to HIVE Inter, and shows warning color
        n.SetHudFont("UninstalledFont")
        eq(n.db.hud.font, "UninstalledFont")
        assert(hudCompact.gph:GetFont():find("Inter", 1, true), "missing font falls back to Inter")
        local _, avail = n.Media.HudFontPath()
        eq(avail, false)

        -- Late LibSharedMedia registration wakes the saved font automatically
        lsmFonts["UninstalledFont"] = "Interface\\AddOns\\LatePack\\Late.ttf"
        for _, cb in ipairs(lsmCallbacks) do
            if cb.event == "LibSharedMedia_Registered" then
                cb.fn("LibSharedMedia_Registered", "font", "UninstalledFont")
            end
        end
        eq(hudCompact.gph:GetFont(), "Interface\\AddOns\\LatePack\\Late.ttf", "late LSM registration applies saved font")

        -- Cold-start custom font (not yet readable by the client) immediately stands in with Inter, never blank
        local coldReady = false
        local coldPath = "Interface\\AddOns\\ColdPack\\Cold.ttf"
        lsmFonts["ColdFont"] = coldPath
        local wrappedProbes = {}
        local function wrapProbe(probe)
            local origWidth = probe.GetStringWidth
            wrappedProbes[probe] = origWidth
            probe.GetStringWidth = function(self)
                if self._font and self._font[1] == coldPath and not coldReady then return 0 end
                return origWidth(self)
            end
        end
        for _, child in ipairs(e.UIParent._children) do
            if child._kind == "FontString" then wrapProbe(child) end
        end
        local origCreateFS = e.UIParent.CreateFontString
        e.UIParent.CreateFontString = function(...)
            local probe = origCreateFS(...)
            wrapProbe(probe)
            return probe
        end
        local timerBase = #e.state.timers
        n.SetHudFont("ColdFont")
        assert(hudCompact.gph:GetFont():find("Inter", 1, true), "unready cold-start font falls back to Inter immediately")
        coldReady = true
        e.state.timers[timerBase + 1].cb()
        eq(hudCompact.gph:GetFont(), coldPath, "switches to cold-start custom font once client loads it")
        e.UIParent.CreateFontString = origCreateFS
        for probe, origWidth in pairs(wrappedProbes) do probe.GetStringWidth = origWidth end

        -- Switching back to default restores Inter
        n.SetHudFont("")
        assert(hudCompact.gph:GetFont():find("Inter", 1, true), "resetting to default restores Inter")

        -- Korean locale lists Korean game fonts without LibSharedMedia
        local _, nk = boot({ locale = "koKR" })
        local koFonts = nk.Media.ListHudFonts()
        eq(koFonts[1].key, "")
        eq(koFonts[1].label, nk.L.FONT_DEFAULT)
        assert(#koFonts >= 4, "Korean client lists built-in Hangul fonts")
        nk.SetHudFont("굵은 글꼴")
        local koPath, koAvail = nk.Media.HudFontPath()
        eq(koPath, "Fonts\\2002B.TTF")
        eq(koAvail, true)
    end)
end
