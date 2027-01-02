-- A second account resets the dungeon while the farmer is offline.
return function(test, eq, boot)
    local OWNER, ZF = "Player-1-A5001", "Zul'Farrak"
    local BOSS = { [600] = "Ukorz", [594] = "Theka" }

    local function inside(e, id, name)
        e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", id or 209, name or ZF
    end
    local function leave(e, sec)
        e.state.now = e.state.now + (sec or 0)
        e.state.inInstance, e.state.instanceType = false, "none"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
    end
    local function wait(e, sec)
        local till = e.state.now + sec
        while true do
            local timers, next = e.state.timers, nil
            for i, t in ipairs(timers) do
                local at = t.scheduledAt + t.delay
                if at <= till and (not next or at < timers[next].scheduledAt + timers[next].delay) then next = i end
            end
            if not next then break end
            local t = table.remove(timers, next)
            local at, count = t.scheduledAt + t.delay, #timers
            e.state.now = math.max(e.state.now, math.floor(at))
            t.cb()
            for i = count + 1, #e.state.timers do e.state.timers[i].scheduledAt = at end
        end
        e.state.now = till
    end
    local function coins(e, gold) e.FireEvent("CHAT_MSG_MONEY", ("You loot %d Gold."):format(gold)) end
    local function kill(e, id) e.FireEvent("ENCOUNTER_END", id, BOSS[id], 1, 5, 1) end

    -- The leader stands in Tanaris unless the case says otherwise.
    local function group(e, o)
        e.state.inGroup = not o.solo
        e.state.isLeader = o.leading == true
        e.state.partyUnits.party1 = { name = "Second", realm = "Rider", guid = "Player-1-BEEF", isLeader = not o.leading }
        e.UnitIsConnected = function() return o.offline ~= true end
        e.UnitPosition = function(unit)
            if o.hidden then return nil end
            if unit == "party1" and not o.here then return 1, 1, 0, 1 end
            return nil, nil, nil, 209
        end
        e.UnitIsVisible = function() return o.visible == true end
        e.GetSubZoneText = function() return o.spot or "" end
    end

    -- 200 seconds, 2 gold and a boss, then offline for 100 seconds.
    local function relog(o)
        o = o or {}
        local e, n = boot({ locale = "enUS", now = o.now or 1700000000, playerGUID = OWNER, savedDB = o.db })
        local book = {}
        local function subscribe(env)
            local _, first = env.HIVEFarmAPI.v1.SubscribeZF("guild", function(s) book.now = s end)
            book.now = first
        end
        if o.mine then subscribe(e) end
        group(e, o)
        if not o.idle then n.Tracker.StartSession() end
        inside(e)
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.FireEvent("LOADING_SCREEN_DISABLED")
        if not o.quiet then
            coins(e, 2)
            kill(e, 600)
        end
        e.state.now = e.state.now + (o.first or 200)
        if o.before then o.before(e, n) end
        if o.reload then e.C_UI.Reload() end
        e.FireEvent("PLAYER_LOGOUT")
        local left = e.state.now
        e, n = boot({ locale = "enUS", now = left + (o.away or 100), playerGUID = OWNER, savedDB = n.db, skipWorld = true })
        if o.mine and not o.unbound then subscribe(e) end
        inside(e)
        if o.slow then e.state.instanceID = 0 end
        group(e, o.back or o)
        if o.arrive then o.arrive(e, n) end
        e.FireEvent("PLAYER_ENTERING_WORLD", not o.reload, o.reload == true)
        return e, n, left, book
    end
    local function visits(n) return select(2, n.Lockouts.GetSlots()) end
    local function asked(e) return e.HIVEFarmLateReset ~= nil and e.HIVEFarmLateReset:IsShown() end
    local function reply(e, id, at, sender)
        e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", ("DONE:%d:%d"):format(id, at), "PARTY", sender or "Second Rider-ForeverEU")
    end

    test("The leader's Farm confirms a missed reset and the visit counts exactly once", function()
        local e, n, left = relog()
        local lead, m = boot({ locale = "enUS", now = left + 40, playerGUID = "Player-1-BEEF" })
        lead.state.inGroup, lead.state.isLeader = true, true
        lead.FireEvent("CHAT_MSG_SYSTEM", lead.INSTANCE_RESET_SUCCESS:format(ZF))
        eq(visits(m), 0)
        local ask = e.state.addonMessages[#e.state.addonMessages]
        eq(ask.msg, "LATE:209:" .. left)
        eq(ask.channel, "PARTY")
        lead.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", ask.msg, "PARTY", "Farmer")
        local answer = lead.state.addonMessages[#lead.state.addonMessages]
        eq(answer.msg, "DONE:209:" .. (left + 40))
        e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", answer.msg, answer.channel, "Second Rider-ForeverEU")
        e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", answer.msg, answer.channel, "Second Rider-ForeverEU")
        eq(visits(n), 2)
        eq(e.HIVEFarmDropToast:IsShown(), true)
        eq(e.HIVEFarmDropToast.name:GetText(), n.L.NOTICE_LATE_RESET)
        eq(e.HIVEFarmDropToast.val:GetText(), "2/5")
        wait(e, 5)
        eq(asked(e), false)
        local old = n.Tracker.GetRunHistory()[1]
        eq(old.duration, 200)
        eq(old.at, left)
        eq(old.copper, 20000)
        coins(e, 3)
        kill(e, 600)
        leave(e, 95)
        local run = n.Tracker.GetRunHistory()[1]
        eq(run.duration, 100)
        eq(run.copper, 30000)
        eq(run.bosses[600], "Ukorz")
        eq(#n.Tracker.GetRunHistory(), 2)
        eq(n.db.session.runsCompleted, 2)
        eq(n.Tracker.GetStats().elapsed, 300)
        eq(visits(n), 2)
        -- The first visit expires an hour after the logout, not after the answer.
        eq(n.Lockouts.TimeLeft(n.Lockouts.GetSlots()[1], e.state.now), 3600 - (e.state.now - left))
    end)

    -- Reported from Zul'Farrak: the 3 seconds ran out before the roster arrived.
    test("A group that loads after the map still asks the leader and the player", function()
        for _, how in ipairs({ "roster", "leader", "online" }) do
            for _, farm in ipairs({ true, false }) do
                local label = how .. tostring(farm)
                local e, n, left = relog({ back = { solo = how == "roster", offline = how == "online" }, arrive = function(e)
                    if how == "leader" then e.state.partyUnits.party1.isLeader = false end
                end })
                local sent = #e.state.addonMessages
                wait(e, 8)
                eq(asked(e), false, label)
                eq(#e.state.addonMessages, sent, label .. " nobody to ask yet")
                group(e, {})
                e.FireEvent("GROUP_ROSTER_UPDATE")
                wait(e, 2)
                eq(e.state.addonMessages[#e.state.addonMessages].msg, "LATE:209:" .. left, label)
                if farm then reply(e, 209, left + 40) end
                wait(e, 5)
                eq(asked(e), not farm, label)
                if not farm then n.Lockouts.AnswerLateReset(true) end
                eq(visits(n), 2, label)
            end
        end
    end)

    test("The leader stays silent about resets it can't know about and after losing the lead", function()
        for _, case in ipairs({ "unknown", "dungeon", "demoted", "failed", "solo" }) do
            local lead = boot({ locale = "enUS", now = 1700000000, playerGUID = "Player-1-BEEF" })
            lead.state.inGroup, lead.state.isLeader = case ~= "solo", true
            local line = case == "failed" and lead.INSTANCE_RESET_FAILED or lead.INSTANCE_RESET_SUCCESS
            lead.FireEvent("CHAT_MSG_SYSTEM", line:format(case == "dungeon" and "Maraudon" or case == "unknown" and "New Dungeon" or ZF))
            lead.state.inGroup = true
            lead.state.isLeader = case ~= "demoted"
            local before = #lead.state.addonMessages
            lead.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "LATE:209:" .. (1700000000 + (case == "unknown" and 0 or -50)), "PARTY", "Farmer")
            eq(#lead.state.addonMessages, before, case)
        end
    end)

    -- Same report: one reset, then a second login at the entrance.
    test("A login without another reset neither asks nor counts if the leader's Farm knows better", function()
        for _, pull in ipairs({ true, false }) do
            local e, n, left = relog({ back = { solo = true } })
            local lead = boot({ locale = "enUS", now = left + 40, playerGUID = "Player-1-BEEF" })
            lead.state.inGroup, lead.state.isLeader = true, true
            lead.FireEvent("CHAT_MSG_SYSTEM", lead.INSTANCE_RESET_SUCCESS:format(ZF))
            local function answer()
                lead.state.now = e.state.now
                lead.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", e.state.addonMessages[#e.state.addonMessages].msg, "PARTY", "Farmer")
                local msg = lead.state.addonMessages[#lead.state.addonMessages].msg
                e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", msg, "PARTY", "Second Rider-ForeverEU")
                return msg
            end
            wait(e, 2)
            group(e, {})
            wait(e, 2)
            eq(answer(), "DONE:209:" .. (left + 40))
            eq(visits(n), 2)
            e.state.now = e.state.now + 10
            e.FireEvent("PLAYER_LOGOUT")
            local again = e.state.now
            e, n = boot({ locale = "enUS", now = again + 20, playerGUID = OWNER, savedDB = n.db, skipWorld = true })
            inside(e)
            group(e, {})
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            if pull then coins(e, 3) end
            eq(answer(), "NONE:209:" .. again)
            wait(e, 12)
            eq(asked(e), false)
            eq(visits(n), 2)
            leave(e, 10)
            eq(#n.Tracker.GetRunHistory(), pull and 2 or 1)
        end
    end)

    test("The very first login without a reset is settled by a leader who was online all along", function()
        for _, since in ipairs({ -500, 40 }) do
            local e, _, left = relog()
            local lead = boot({ locale = "enUS", now = left + since, playerGUID = "Player-1-BEEF" })
            lead.state.inGroup, lead.state.isLeader, lead.state.now = true, true, e.state.now
            lead.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", e.state.addonMessages[#e.state.addonMessages].msg, "PARTY", "Farmer")
            local answer = lead.state.addonMessages[#lead.state.addonMessages]
            eq(answer and answer.msg, since < 0 and "NONE:209:" .. left or nil)
        end
    end)

    test("The leader is recognised in every shape Forever delivers names", function()
        local units = { { "Second", "Rider" }, { "Second Rider" }, { "Second" } }
        local senders = { "Second Rider-ForeverEU", "Second-Rider-ForeverEU-EU", "Second-Rider", "Second Rider" }
        for _, unit in ipairs(units) do
            for _, sender in ipairs(senders) do
                local label = table.concat(unit, "+") .. " " .. sender
                local e, n, left = relog()
                e.state.partyUnits.party1.name, e.state.partyUnits.party1.realm = unit[1], unit[2]
                e.state.partyUnits.party2 = { name = "Second", realm = "Stranger", isLeader = false }
                if unit[2] then
                    reply(e, 209, left + 40, "Second Riders-ForeverEU")
                    eq(visits(n), 1, label)
                end
                reply(e, 209, left + 40, sender)
                eq(visits(n), 2, label)
            end
        end
    end)

    test("Only the group leader's word on this very logout calls the question off", function()
        for _, case in ipairs({ "sender", "dungeon", "logout" }) do
            local e, n, left = relog()
            e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", ("NONE:%d:%d"):format(case == "dungeon" and 349 or 209,
                case == "logout" and left - 1 or left), "PARTY", case == "sender" and "Second Stranger-ForeverEU" or "Second Rider-ForeverEU")
            wait(e, 5)
            eq(asked(e), true, case)
            eq(visits(n), 1, case)
        end
    end)

    test("Only a matching answer from the group leader counts", function()
        for _, case in ipairs({ "sender", "dungeon", "before", "after", "channel", "text" }) do
            local e, n, left = relog()
            if case == "sender" then reply(e, 209, left + 40, "Second Stranger-ForeverEU")
            elseif case == "dungeon" then reply(e, 349, left + 40)
            elseif case == "before" then reply(e, 209, left - 1)
            elseif case == "after" then reply(e, 209, e.state.now + 60)
            elseif case == "channel" then
                e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "DONE:209:" .. (left + 40), "GUILD", "Second")
            else e.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "DONE:209:", "PARTY", "Second Rider-ForeverEU") end
            eq(visits(n), 1, case)
            wait(e, 5)
            eq(asked(e), true, case)
        end
    end)

    test("Without the leader's Farm a short question appears and each button does what it says", function()
        for _, early in ipairs({ "none", "before", "after" }) do
            for _, fresh in ipairs({ true, false }) do
                local label = early .. tostring(fresh)
                local e, n, left = relog()
                if early == "before" then coins(e, 3) end
                eq(asked(e), false, "the leader gets a moment first")
                wait(e, 5)
                eq(asked(e), true, label)
                eq(visits(n), 1, label)
                if early == "after" then coins(e, 3) end
                local f = e.HIVEFarmLateReset
                eq(f.title:GetText(), n.L.LATE_RESET_ASK)
                local button = fresh and f.fresh or f.keep
                button._scripts.OnClick(button, "LeftButton")
                eq(asked(e), false, label)
                if early == "none" then coins(e, 3) end
                kill(e, 594)
                leave(e, 95)
                eq(visits(n), fresh and 2 or 1, label)
                local rows = n.Tracker.GetRunHistory()
                eq(#rows, fresh and 2 or 1, label)
                eq(rows[1].duration, fresh and 100 or 300, label)
                eq(rows[1].copper, fresh and 30000 or 50000, label)
                eq(rows[1].measured, true, label)
                eq(rows[1].bosses[594], "Theka", label)
                eq(rows[1].bosses[600], not fresh and "Ukorz" or nil, label)
                if fresh then eq(rows[2].at, left, label) end
                eq(n.db.session.runsCompleted, fresh and 2 or 1, label)
                eq(n.Tracker.GetStats().elapsed, 300, label)
                eq(n.db.session.rawCopper, 50000, label)
                local zone = n.db.lifetime.zones["inst:209"]
                eq(zone.runs, fresh and 2 or 1, label)
                eq(zone.measuredCopper, 50000, label)
                eq(zone.measuredSec, 300, label)
                eq(n.db.activeInstances[OWNER].late, nil)
            end
        end
    end)

    test("A reconnect that cannot hide a reset never asks and never changes the run", function()
        local cases = {
            reload = { reload = true }, solo = { solo = true }, leading = { leading = true },
            offline = { offline = true }, here = { here = true }, visible = { hidden = true, visible = true },
            left = { back = { solo = true } }, spot = { back = { spot = "The Pit" },
                before = function(e) e.GetSubZoneText = function() return "The Pit" end end },
        }
        for name, o in pairs(cases) do
            for _, pull in ipairs({ "none", "early", "late" }) do
                local label = name .. " " .. pull
                local e, n = relog(o)
                if pull == "early" then coins(e, 3) end
                wait(e, 12)
                eq(asked(e), false, label)
                if pull == "late" then coins(e, 3) end
                eq(n.db.run.elapsed, 200, label)
                leave(e, 88)
                eq(visits(n), 1, label)
                eq(#n.Tracker.GetRunHistory(), 1, label)
                eq(n.Tracker.GetRunHistory()[1].duration, 300, label)
            end
        end
    end)

    test("A named area only rules a reset out if it isn't the door", function()
        for spot, wanted in pairs({ ["The Pit"] = false, ["Entrance"] = true, [""] = true }) do
            local e = relog({ spot = "Entrance", back = { spot = spot },
                before = function(x) x.GetSubZoneText = function() return "The Pit" end end })
            wait(e, 5)
            eq(asked(e), wanted, spot)
        end
        local e = relog({ spot = "Entrance" })
        wait(e, 5)
        eq(asked(e), true, "logged out at the door")
    end)

    test("An unanswered question leaves the count alone through exits, deaths, reloads and logouts", function()
        for _, how in ipairs({ "exit", "death", "reload", "logout", "transfer", "new" }) do
            for _, pull in ipairs({ true, false }) do
                local label = how .. tostring(pull)
                local e, n = relog()
                wait(e, 5)
                eq(asked(e), true, label)
                if pull then coins(e, 3) end
                if how == "death" then
                    e.state.deadOrGhost = true
                    leave(e, 5)
                    eq(asked(e), false, "no question for a ghost")
                    e.state.now, e.state.deadOrGhost = e.state.now + 10, false
                    inside(e)
                    e.FireEvent("ZONE_CHANGED_NEW_AREA")
                    eq(asked(e), true, "back at the corpse")
                    leave(e, 90)
                elseif how == "reload" or how == "logout" then
                    if how == "reload" then e.C_UI.Reload() end
                    e.state.now = e.state.now + 5
                    e.FireEvent("PLAYER_LOGOUT")
                    e, n = boot({ locale = "enUS", now = e.state.now, playerGUID = OWNER, savedDB = n.db, skipWorld = true })
                    inside(e)
                    group(e, {})
                    e.FireEvent("PLAYER_ENTERING_WORLD", how == "logout", how == "reload")
                    if how == "reload" then eq(asked(e), true, "still open after a reload") end
                    wait(e, 5)
                    eq(asked(e), true, label)
                    leave(e, 85)
                elseif how == "transfer" then
                    e.state.now = e.state.now + 95
                    inside(e, 349, "Maraudon")
                    e.FireEvent("ZONE_CHANGED_NEW_AREA")
                elseif how == "new" then
                    n.Tracker.NewSession()
                    leave(e, 95)
                else
                    leave(e, 95)
                end
                eq(asked(e), false, label)
                eq(visits(n), how == "transfer" and 2 or 1, label)
                eq(#n.Tracker.GetRunHistory(), 1, label)
                local run = n.Tracker.GetRunHistory()[1]
                eq(run.duration, 300, label)
                eq(run.copper, pull and 50000 or 20000, label)
                eq(n.db.run and n.db.run.instanceID, how == "transfer" and 349 or nil, label)
            end
        end
    end)

    test("A pull before the map has loaded still belongs to the run after the login", function()
        for _, fresh in ipairs({ true, false }) do
            local e, n = relog({ slow = true })
            coins(e, 3)
            e.state.now = e.state.now + 4
            e.state.instanceID = 209
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            wait(e, 5)
            eq(asked(e), true)
            n.Lockouts.AnswerLateReset(fresh)
            leave(e, 91)
            local rows = n.Tracker.GetRunHistory()
            eq(#rows, fresh and 2 or 1)
            eq(rows[1].duration, fresh and 100 or 300)
            eq(rows[1].copper, fresh and 30000 or 50000)
            eq(n.Tracker.GetStats().elapsed, 300)
            eq(visits(n), fresh and 2 or 1)
        end
    end)

    test("A pause around the answer costs neither run any time", function()
        for _, fresh in ipairs({ true, false }) do
            local e, n = relog()
            wait(e, 5)
            n.Tracker.PauseSession()
            e.state.now = e.state.now + 50
            n.Lockouts.AnswerLateReset(fresh)
            e.state.now = e.state.now + 50
            n.Tracker.StartSession()
            coins(e, 3)
            leave(e, 95)
            eq(n.Tracker.GetRunHistory()[1].duration, fresh and 100 or 300)
            eq(n.Tracker.GetStats().elapsed, 300)
        end
    end)

    test("Nothing to split: a visit without a pull, a session never started and a long absence", function()
        for _, fresh in ipairs({ true, false }) do
            local e, n = relog({ quiet = true })
            wait(e, 5)
            n.Lockouts.AnswerLateReset(fresh)
            coins(e, 3)
            leave(e, 95)
            eq(visits(n), fresh and 2 or 1)
            eq(#n.Tracker.GetRunHistory(), 1)
            eq(n.Tracker.GetRunHistory()[1].copper, 30000)
            eq(n.Tracker.GetRunHistory()[1].duration, fresh and 100 or 300)

            e, n = relog({ idle = true })
            wait(e, 5)
            n.Lockouts.AnswerLateReset(fresh)
            leave(e, 95)
            eq(visits(n), fresh and 2 or 1)
            eq(n.db.session.running, false)

            e, n = relog({ away = 7200 })
            wait(e, 5)
            n.Lockouts.AnswerLateReset(fresh)
            eq(visits(n), 1, "the first visit is older than an hour")
            coins(e, 3)
            leave(e, 95)
            eq(n.Tracker.GetRunHistory()[1].duration, fresh and 100 or 300)
        end
    end)

    test("A counted reset keeps the five-visit limit and clears an outdated refusal", function()
        local e, n = relog({ before = function(e, n)
            for i = 1, 3 do n.Lockouts.RecordSlot("Maraudon", 349, e.state.now - 100 * i) end
        end })
        n.db.entryDeniedUntil = e.state.now + 1000
        wait(e, 5)
        n.Lockouts.AnswerLateReset(true)
        eq(visits(n), 5)
        eq(n.db.entryDeniedUntil, nil)
        n.Lockouts.AnswerLateReset(true)
        eq(visits(n), 5, "a second click finds nothing to count")
    end)

    test("Unreadable group data neither breaks the login nor counts anything", function()
        for _, mode in ipairs({ "secret", "error", "missing" }) do
            local e, n = relog({ arrive = function(e)
                for _, fn in ipairs({ "UnitPosition", "UnitIsVisible", "UnitIsConnected", "GetSubZoneText" }) do
                    if mode == "missing" then e[fn] = nil
                    elseif mode == "error" then e[fn] = function() error("restricted") end
                    else
                        e.state.secretValues["hidden"] = true
                        e[fn] = function() return "hidden", "hidden", "hidden", "hidden" end
                    end
                end
            end })
            coins(e, 3)
            wait(e, 5)
            eq(visits(n), 1, mode)
            eq(asked(e), true, mode)
        end
    end)

    test("The Mine books both halves like a normal reset or one visit without a question", function()
        local function total(o, answer)
            o.mine = true
            local e, n, left, book = relog(o)
            wait(e, 5)
            if answer ~= nil then eq(asked(e), true) end
            coins(e, 3)
            if answer ~= nil then n.Lockouts.AnswerLateReset(answer) end
            leave(e, 95)
            wait(e, 20)
            return book.now, e, n, left
        end
        for _, away in ipairs({ 100, 1000 }) do
            local plain = total({ solo = true, away = away })
            local kept = total({ away = away }, false)
            for _, key in ipairs({ "copper", "seconds", "runs", "pending", "bestCopper", "bestEnd" }) do
                eq(kept[key], plain[key], key .. away)
            end
            local reset = total({ solo = true, away = away, before = function(_, n)
                n.db.activeInstances[OWNER].resetOffline = true
            end })
            local fresh = total({ away = away }, true)
            for _, key in ipairs({ "copper", "seconds", "runs", "pending", "bestCopper", "bestEnd" }) do
                eq(fresh[key], reset[key], key .. away)
            end
            eq(fresh.runs, 2)
            eq(plain.runs, 1)
        end
    end)

    -- The same evening without a group, or with a reset this client saw.
    -- Every figure has to match, whatever happened before the answer.
    local function figures(o, answer)
        o.mine = true
        local first = o.first or 200
        local e, n = boot({ locale = "enUS", now = 1700000000, playerGUID = OWNER })
        local db = n.db
        if o.best then
            group(e, { solo = true })
            local _, start = e.HIVEFarmAPI.v1.SubscribeZF("guild", function() end)
            eq(start.runs, 0)
            for _ = 1, 3 do
                n.Tracker.StartSession()
                inside(e)
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                coins(e, 1)
                kill(e, 600)
                leave(e, 250)
                e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format(ZF))
                e.state.now = e.state.now + 5
            end
        end
        e.FireEvent("PLAYER_LOGOUT")
        o.db, o.now = db, e.state.now + 10
        local book
        local _
        e, n, _, book = relog(o)
        local before = #e.state.chat
        if o.pull == "early" then coins(e, 3) end
        wait(e, 5)
        if o.pull == "shown" then coins(e, 3) end
        local said = 0
        for i = before + 1, #e.state.chat do if e.state.chat[i]:find("New best time", 1, true) then said = said + 1 end end
        if answer ~= nil then
            eq(asked(e), true)
            if answer ~= "ignore" then n.Lockouts.AnswerLateReset(answer) end
        end
        if not o.pull then coins(e, 3) end
        kill(e, 594)
        leave(e, 95)
        wait(e, 20)
        local rows, zone, best = n.Tracker.GetRunHistory(), n.db.lifetime.zones["inst:209"], n.db.bestRuns["209"]
        local out = { visits = visits(n), rows = #rows, first = first, early = said, session = n.Tracker.GetStats().elapsed,
            completed = n.db.session.runsCompleted, gold = n.db.session.rawCopper, runs = zone and zone.runs, runSec = zone and zone.runSec,
            measured = zone and zone.measuredSec, copper = zone and zone.measuredCopper,
            best = best and best.bestSec, routes = best and best.runs and #best.runs }
        for i, r in ipairs(rows) do
            -- A continued visit never celebrates the first time on a route.
            out["row" .. i] = ("%d %d %s %s"):format(r.duration, r.copper, tostring(r.measured), tostring(o.best and r.isNewPB))
        end
        for _, key in ipairs({ "copper", "seconds", "runs", "pending", "bestCopper", "bestEnd" }) do out["mine_" .. key] = book.now[key] end
        return out
    end
    local function same(a, b, label)
        for key, v in pairs(b) do eq(a[key], v, label .. " " .. key) end
        for key in pairs(a) do assert(b[key] ~= nil, label .. " extra " .. key) end
    end

    test("Every figure matches a login without a question, for short, quiet and regular first halves", function()
        for _, half in ipairs({ { 200, false }, { 200, true }, { 20, false }, { 20, true } }) do
            for _, best in ipairs({ false, true }) do
                for _, pull in ipairs({ "early", "shown", false }) do
                    local label = ("%d %s %s %s"):format(half[1], tostring(half[2]), tostring(best), tostring(pull))
                    local function case(extra)
                        local o = { first = half[1], quiet = half[2], best = best, pull = pull }
                        for k, v in pairs(extra or {}) do o[k] = v end
                        return o
                    end
                    local plain = figures(case({ solo = true }))
                    same(figures(case(), false), plain, label .. " kept")
                    same(figures(case(), "ignore"), plain, label .. " ignored")
                    eq(plain.early, 0)
                    local reset = figures(case({ solo = true, before = function(_, n)
                        n.db.activeInstances[OWNER].resetOffline = true
                    end }))
                    local fresh = figures(case(), true)
                    eq(fresh.early, 0, label)
                    reset.early = 0
                    same(fresh, reset, label .. " fresh")
                end
            end
        end
    end)

    test("A record from before the logout is announced with the answer, never during the question", function()
        for _, fresh in ipairs({ true, false }) do
            local e, n = boot({ locale = "enUS", now = 1700000000, playerGUID = OWNER })
            group(e, { solo = true })
            for _ = 1, 3 do
                n.Tracker.StartSession()
                inside(e)
                e.FireEvent("ZONE_CHANGED_NEW_AREA")
                coins(e, 1)
                kill(e, 600)
                leave(e, 250)
                e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format(ZF))
                e.state.now = e.state.now + 5
            end
            e.FireEvent("PLAYER_LOGOUT")
            e, n = relog({ db = n.db, now = e.state.now + 10 })
            local function said()
                local count = 0
                for _, line in ipairs(e.state.chat) do if line:find("New best time", 1, true) then count = count + 1 end end
                return count
            end
            wait(e, 5)
            coins(e, 3)
            eq(said(), 0)
            n.Lockouts.AnswerLateReset(fresh)
            eq(said(), fresh and 1 or 0)
        end
    end)

    test("A question doesn't outlive a run given up as a ghost", function()
        for _, pull in ipairs({ true, false }) do
            local e, n = relog()
            wait(e, 5)
            if pull then coins(e, 3) end
            e.state.deadOrGhost = true
            leave(e, 20)
            e.state.deadOrGhost, e.state.resting = false, true
            e.FireEvent("PLAYER_UPDATE_RESTING")
            e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            eq(n.db.run, nil)
            e.state.now, e.state.resting = e.state.now + 900, false
            inside(e)
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            eq(asked(e), false)
            n.Lockouts.AnswerLateReset(true)
            eq(visits(n), 1)
            n.Tracker.StartSession()
            coins(e, 4)
            leave(e, 95)
            eq(#n.Tracker.GetRunHistory(), 1)
            eq(n.Tracker.GetRunHistory()[1].duration, 320)
            eq(n.Tracker.GetRunHistory()[1].copper, pull and 90000 or 60000)
        end
    end)

    test("The leader's answer still counts after an instant pull, even from inside the new copy", function()
        local e, n, left = relog({ here = true })
        coins(e, 3)
        reply(e, 209, left + 40)
        eq(visits(n), 2)
        leave(e, 100)
        eq(n.Tracker.GetRunHistory()[1].copper, 30000)
        eq(n.Tracker.GetRunHistory()[1].duration, 100)
        eq(n.Tracker.GetRunHistory()[2].copper, 20000)
    end)

    test("The Mine counts both visits if the guild is only known after the leader's answer", function()
        for _, how in ipairs({ "answer", "kept", "seen" }) do
            local e, n, left = relog({ mine = true, unbound = true, solo = how == "seen", before = function(_, n)
                if how == "seen" then n.db.activeInstances[OWNER].resetOffline = true end
            end })
            if how == "answer" then reply(e, 209, left + 40) end
            local now
            local _, first = e.HIVEFarmAPI.v1.SubscribeZF("guild", function(s) now = s end)
            now = now or first
            wait(e, 5)
            if how == "kept" then n.Lockouts.AnswerLateReset(false) end
            coins(e, 3)
            leave(e, 95)
            wait(e, 20)
            eq(now.runs, how == "kept" and 1 or 2, how)
            eq(now.seconds, 300, how)
            eq(now.copper, 50000, how)
        end
    end)

    test("The confirmation never shows more than five of five", function()
        local e, n = relog({ before = function(e, n)
            for i = 1, 4 do n.Lockouts.RecordSlot("Maraudon", 349, e.state.now - 100 * i) end
        end })
        wait(e, 5)
        n.Lockouts.AnswerLateReset(true)
        eq(e.HIVEFarmDropToast.val:GetText(), "5/5")
    end)

    -- Random evenings, once with the question and once without. Anything a
    -- player does before answering has to end up in the same place.
    local GEAR = "|cff1eff00|Hitem:10002::::::::60:::::::|h[Boots]|h|r"
    local FANG = "|cff9d9d9d|Hitem:9001::::::::60:::::::|h[Broken Fang]|h|r"
    local DUST = "|cffffffff|Hitem:11137::::::::60:::::::|h[Vision Dust]|h|r"
    local function goods(e)
        e.state.items[10002] = { id = 10002, name = "Boots", link = GEAR, quality = 2, sellPrice = 8000, bindType = 2, classID = 4 }
        e.state.items[9001] = { id = 9001, name = "Broken Fang", link = FANG, quality = 0, sellPrice = 700 }
        e.state.items[11137] = { id = 11137, name = "Vision Dust", link = DUST, quality = 1, sellPrice = 300 }
    end
    local function loot(e, link) e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link)) end
    local function disenchant(n)
        local s = n.db.session
        for _, row in ipairs(s.recent) do
            if row.link == GEAR and s.items[row.key] then
                n.Tracker.DecrementItem(row.key, 1, { zone = row.zone, run = row.run })
                n.Tracker.AddLootedItem(DUST, 11137, 2, { session = s, zone = row.zone, run = row.run, disenchant = true })
                return
            end
        end
    end
    test("A late auction quote only reprices gear still held after disenchanting on login", function()
        local quote
        local function items(e)
            goods(e)
            e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function(_, link)
                if link == GEAR then return quote end
            end } } }
        end
        local e, n = relog({ before = function(e)
            items(e)
            loot(e, GEAR)
            loot(e, GEAR)
        end, arrive = items })
        disenchant(n)
        quote = 40000
        n.Prices.InvalidateCache()
        n.Emit("PRICES_UPDATED")
        wait(e, 5)
        n.Lockouts.AnswerLateReset(false)
        leave(e, 40)
        local run = n.db.runHistory[1]
        eq(run.copper, 20000 + 38000 + 600, "coins, one pair of boots and two dust")
        eq(run.confirmed, 20600)
        eq(run.copper, n.Tracker.GetStats().gross)
    end)

    test("New on an alt preserves the materials of a parked run with an unanswered reset", function()
        local e, n = relog({ before = function(e) goods(e); loot(e, GEAR) end, arrive = goods })
        wait(e, 5)
        eq(asked(e), true)
        disenchant(n)
        e.FireEvent("PLAYER_LOGOUT")
        local alt, other = boot({ playerGUID = "Player-1-ABC", savedDB = n.db, now = e.state.now + 10 })
        other.Tracker.NewSession()
        eq(other.db.sessionLog[1].copper, 20600)
        alt.FireEvent("PLAYER_LOGOUT")
        e, n = boot({ playerGUID = OWNER, savedDB = other.db, now = alt.state.now + 10, skipWorld = true })
        inside(e)
        e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        wait(e, 15)
        leave(e, 40)
        eq(#n.db.runHistory, 1)
        eq(n.db.runHistory[1].copper, 20600)
        eq(n.db.runHistory[1].confirmed, 20600)
        eq(n.Tracker.GetStats().gross, 0)
    end)

    local STEPS = {
        coins = function(e) coins(e, 1) end,
        fang = function(e) loot(e, FANG) end,
        gear = function(e) loot(e, GEAR) end,
        dust = function(_, n) disenchant(n) end,
        boss = function(e) kill(e, 600) end,
        second = function(e) kill(e, 594) end,
        pause = function(_, n) n.Tracker.PauseSession() end,
        start = function(_, n) n.Tracker.StartSession() end,
        new = function(_, n) n.Tracker.NewSession() end,
        ghost = function(e)
            e.state.deadOrGhost = true
            leave(e, 10)
            e.state.now, e.state.deadOrGhost = e.state.now + 20, false
            inside(e)
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
        end,
    }
    local NAMES = { "coins", "coins", "fang", "gear", "gear", "dust", "dust", "boss", "second", "pause", "start", "start", "new", "ghost", "reload" }

    local function evening(plan, mode)
        local e, n = boot({ locale = "enUS", now = 1700000000, playerGUID = OWNER })
        goods(e)
        group(e, { solo = true })
        for i = 1, plan.records do
            n.Tracker.StartSession()
            inside(e)
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            coins(e, i)
            kill(e, 600)
            leave(e, 200 + i)
            e.FireEvent("CHAT_MSG_SYSTEM", e.INSTANCE_RESET_SUCCESS:format(ZF))
            e.state.now = e.state.now + 5
        end
        local solo = mode == "plain" or mode == "reset"
        local book = {}
        local function relogin(reload, away)
            if reload then e.C_UI.Reload() end
            e.FireEvent("PLAYER_LOGOUT")
            if mode == "reset" and not reload then n.db.activeInstances[OWNER].resetOffline = true end
            e, n = boot({ locale = "enUS", now = e.state.now + away, playerGUID = OWNER, savedDB = n.db, skipWorld = true })
            goods(e)
            local _, first = e.HIVEFarmAPI.v1.SubscribeZF("guild", function(b) book.now = b end)
            book.now = first
            inside(e)
            group(e, { solo = solo })
            e.FireEvent("PLAYER_ENTERING_WORLD", not reload, reload)
        end
        local function play(steps)
            for _, step in ipairs(steps) do
                if step[1] == "reload" then relogin(true, 3) else STEPS[step[1]](e, n) end
                e.state.now = e.state.now + step[2]
            end
        end
        e.HIVEFarmAPI.v1.SubscribeZF("guild", function() end)
        group(e, { solo = solo })
        n.Tracker.StartSession()
        inside(e)
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        play(plan.before)
        relogin(false, plan.away)
        play(plan.early)
        wait(e, 5)
        play(plan.open)
        if not solo then
            eq(asked(e), true, "asked")
            if mode ~= "ignored" then n.Lockouts.AnswerLateReset(mode == "fresh") end
        end
        play(plan.after)
        leave(e, 40)
        wait(e, 20)

        local out, db = {}, n.db
        for i, row in ipairs((n.Lockouts.GetSlots())) do
            out["slot" .. i] = ("%d %d"):format(row.time - 1700000000, n.Lockouts.TimeLeft(row, e.state.now))
        end
        for i, r in ipairs(db.runHistory) do
            local names = {}
            for id in pairs(r.bosses or {}) do names[#names + 1] = id end
            table.sort(names)
            out["run" .. i] = table.concat({ r.duration, r.copper, r.confirmed, r.at - 1700000000, tostring(r.measured),
                tostring(r.missedActivity), tostring(r.pb), table.concat(names, "+") }, " ")
        end
        for i, r in ipairs(db.sessionLog) do out["log" .. i] = table.concat({ r.elapsed, r.copper, r.runs }, " ") end
        local s, zone, rec = db.session, db.lifetime.zones["inst:209"] or {}, db.bestRuns["209"] or {}
        out.session = table.concat({ n.Tracker.GetStats().elapsed, s.rawCopper, s.itemCopper, s.runsCompleted, s.zoneElapsed["inst:209"] or 0 }, " ")
        for _, key in ipairs({ "runs", "runSec", "measuredRuns", "measuredSec", "measuredCopper" }) do out["zone_" .. key] = zone[key] or 0 end
        out.best = tostring(rec.bestSec) .. " " .. tostring(rec.lastSec) .. " " .. (rec.runs and #rec.runs or 0)
        for _, key in ipairs({ "copper", "seconds", "runs", "pending", "bestCopper", "bestEnd" }) do out["mine_" .. key] = book.now[key] or 0 end
        return out
    end

    local function draw(seed)
        local x = seed * 7919 % 2147483647
        local function rnd(k)
            x = x * 16807 % 2147483647
            return x % k + 1
        end
        local function steps(most)
            local list = {}
            for i = 1, rnd(most + 1) - 1 do list[i] = { NAMES[rnd(#NAMES)], rnd(40) } end
            return list
        end
        local plan = { records = (rnd(3) - 1) * 2, away = ({ 30, 300, 1200 })[rnd(3)] }
        plan.before, plan.early, plan.open, plan.after = steps(5), steps(2), steps(4), steps(3)
        for _, step in ipairs(plan.early) do step[2] = 0 end
        return plan
    end
    local function describe(seed, plan)
        local text = { "seed " .. seed, "records " .. plan.records, "away " .. plan.away }
        for _, part in ipairs({ "before", "early", "open", "after" }) do
            local names = {}
            for i, step in ipairs(plan[part]) do names[i] = step[1] .. step[2] end
            text[#text + 1] = part .. ":" .. table.concat(names, ",")
        end
        return table.concat(text, " ")
    end

    test("Random evenings give the same figures with and without the question", function()
        local first, last = tonumber(os.getenv("LATE_FROM")) or 1, tonumber(os.getenv("LATE_TO")) or 20
        local errors, plans = {}, {}
        local function fixed(before, early, open, after)
            plans[#plans + 1] = { records = 2, away = 300, before = before, early = early or {}, open = open or {}, after = after or {} }
        end
        fixed({ { "gear", 40 } }, nil, { { "coins", 5 }, { "dust", 5 } })
        fixed({ { "gear", 40 } }, { { "dust", 0 } }, { { "new", 5 } })
        fixed({ { "gear", 40 } }, { { "gear", 0 }, { "dust", 0 } }, { { "reload", 5 } }, { { "dust", 5 } })
        fixed({ { "coins", 90 } }, nil, { { "new", 5 } }, { { "coins", 5 } })
        fixed({ { "coins", 90 } }, nil, { { "pause", 5 }, { "coins", 5 }, { "start", 5 } })
        fixed({ { "coins", 10 }, { "new", 11 } }, nil, { { "coins", 40 } })
        fixed({ { "coins", 8 } }, nil, { { "pause", 36 } }, { { "new", 36 }, { "coins", 5 } })
        for seed = first, last do plans[#plans + 1] = draw(seed) end
        for seed, plan in ipairs(plans) do
            for _, pair in ipairs({ { "kept", "plain" }, { "ignored", "plain" }, { "fresh", "reset" } }) do
                local ok, err = pcall(function()
                    same(evening(plan, pair[1]), evening(plan, pair[2]), pair[1])
                end)
                if not ok then errors[#errors + 1] = tostring(err) .. " | " .. describe(seed, plan) end
            end
        end
        if #errors > 0 then error(#errors .. " differ\n" .. table.concat(errors, "\n", 1, math.min(#errors, 14)), 0) end
    end)

    test("The leader's Farm still confirms a reset after its own reload, but not for another character", function()
        for _, guid in ipairs({ "Player-1-BEEF", "Player-1-CAFE" }) do
            local lead, m = boot({ locale = "enUS", now = 1700000000, playerGUID = "Player-1-BEEF" })
            lead.state.inGroup, lead.state.isLeader = true, true
            lead.FireEvent("CHAT_MSG_SYSTEM", lead.INSTANCE_RESET_SUCCESS:format(ZF))
            lead.FireEvent("PLAYER_LOGOUT")
            lead = boot({ locale = "enUS", now = 1700000010, playerGUID = guid, savedDB = m.db })
            lead.state.inGroup, lead.state.isLeader = true, true
            lead.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "LATE:209:1699999990", "PARTY", "Farmer")
            local answer = lead.state.addonMessages[#lead.state.addonMessages]
            eq(answer and answer.msg, guid == "Player-1-BEEF" and "DONE:209:1700000000" or nil)
        end
    end)

    test("Pausing in combat before logout stays measured across a kept visit when left without resuming", function()
        local e, n = relog({ before = function(x, m)
            x.state.combat = true
            m.Tracker.PauseSession()
            x.state.combat = false
        end })
        wait(e, 5)
        n.Lockouts.AnswerLateReset(false)
        leave(e, 10)
        eq(#n.Tracker.GetRunHistory(), 1)
        eq(n.Tracker.GetRunHistory()[1].measured, true)
        eq(n.Tracker.GetRunHistory()[1].missedActivity, nil)
    end)
end
