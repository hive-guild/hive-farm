-- With repairs or consumables taken off, every split still has to add up to the value shown with it.
return function(test, eq, boot)
    local function find(e, field)
        for _, f in ipairs(e.state.frames) do
            if f[field] ~= nil then return f end
        end
    end

    -- "-1,234g", "12g 05s", "1g 02s 03c" -> copper
    local function copper(text)
        local sign = text:find("^%-") and -1 or 1
        local plain = text:gsub("[%.,](%d%d%d)", "%1")
        local function part(unit) return tonumber(plain:match("(%d+)" .. unit)) or 0 end
        return sign * (part("g") * 10000 + part("s") * 100 + part("c"))
    end

    local function set(n, raw, vendor, estimate, repairs, consumables)
        local s = n.db.session
        s.rawCopper, s.vendorCopper, s.ahEstCopper = raw, vendor, estimate
        s.itemCopper = vendor + estimate
        s.repairCopper, s.consumableCopper = repairs or 0, consumables or 0
        n.Emit("TRACKER_UPDATED")
    end

    local function tooltip(e, owner)
        owner._scripts.OnEnter(owner)
        return table.concat(e.GameTooltip.lines, "\n")
    end

    local CASES = {
        -- raw, vendor, estimate, repairs, consumables
        { 123456, 45678, 98765, 0, 0 },
        { 123456, 45678, 98765, 34567, 0 },
        { 123456, 45678, 98765, 34567, 12399 },
        { 20000, 0, 95000, 130000, 0 },          -- costs beyond the safe part
        { 20099, 5099, 0, 70050, 0 },            -- a loss without any estimate
        { 629000, 0, 609000, 0, 0 },             -- 62.9g + 60.9g = 123.8g
        { 1629000, 5000, 609000, 40100, 990 },
        { 9999999, 1234567, 7654321, 1111111, 222222 },
        { 40, 0, 0, 0, 0 },
        { 10000, 0, 0, 10020, 0 },
        { 10000000, 0, 0, 10005000, 0 },
        { 10000000, 0, 0, 100, 0 },
        { 20000, 0, 1050000, 95700, 0 },         -- a part above 100g, the value below
        { 30000, 0, 1050000, 104300, 1234 },
        { 10200000, 5000, 0, 249000, 0 },        -- safe above 1,000g, the total below
        { 40000, 0, 10050055, 1249000, 0 },
        { 33716286, 20734, 330, 382363, 0 },     -- an estimate too small for whole gold
    }
    -- Around every size where an amount drops its silver or copper, from one silver earned.
    local seed = 142
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return math.floor(seed / 65536) % n end
    for i = 1, 150 do
        local edge = ({ 100, 10000, 1000000, 10000000 })[i % 4 + 1]
        CASES[#CASES + 1] = { 100 + rnd(2) * rnd(30000) * edge / 100, rnd(9999), rnd(3) * rnd(30000) * edge / 100,
            math.min(rnd(3) * rnd(10000) * edge / 100, 3000000 + rnd(9999)), rnd(2) * rnd(9999) } -- repairs up to 300g
    end

    test("The earnings split adds up to the session value in the tile, costs or not", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.db.prices.deductConsumables = true
            n.db.hud.showSplit = true
            n.HUD.SetShown(true)
            n.Tracker.StartSession()
            local hud = find(e, "runBlock")
            for i, case in ipairs(CASES) do
                set(n, unpack(case))
                local total = copper((hud.totalVal:GetText():gsub("%*", "")))
                local first, second = copper(hud.splitVal1:GetText()), copper(hud.splitVal2:GetText())
                eq(first + second, total, ("%s case %d: %s + %s = %s"):format(locale, i,
                    hud.splitVal1:GetText(), hud.splitVal2:GetText(), hud.totalVal:GetText()))
                eq(hud.splitLbl1:GetText(), case[3] > 0 and n.L.STATS_SORT_SAFE or n.L.RAW_GOLD)
            end
            set(n, 0, 0, 8888868, 8888888)
            eq(hud.splitVal1._font[2], 12)
            eq(copper(hud.splitVal1:GetText()) + copper(hud.splitVal2:GetText()), -20)
            set(n, 20000, 0, 95000, 130000)
            eq(hud.splitVal1._font[2], 13)
            eq(hud.splitVal1:GetText(), "-11g 00s")
            eq(hud.splitVal1._textColor[1], n.UI.COLOR.emberRim[1], "a loss looks like one")
            n.db.prices.deductRepairs = false
            n.Emit("TRACKER_UPDATED")
            eq(hud.splitVal1:GetText(), "2g 00s", "nothing comes off when costs aren't deducted")
        end
    end)

    test("Session tooltips list safe gold, costs, estimate and net in exact coins", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local L = n.L
            n.db.prices.deductConsumables = true
            n.HUD.SetShown(true)
            n.Tracker.StartSession()
            set(n, 1234567, 45678, 987654, 34567, 12399)
            n.Window.Show("session")
            for _, owner in ipairs({ find(e, "runBlock").gphBlock, find(e, "slotRows").kpis[2] }) do
                local tip, at = tooltip(e, owner), 0
                for _, row in ipairs({ { L.STATS_CONFIRMED, "128g 02s 45c" }, { L.REPAIRS, "-3g 45s 67c" },
                    { L.CONSUMABLES, "-1g 23s 99c" }, { L.STATS_AH_EST, "98g 76s 54c" }, { L.NET_VALUE, "222g 09s 33c*" } }) do
                    local from = tip:find(row[1], at + 1, true)
                    assert(from, row[1] .. " in order: " .. tip)
                    at = tip:find(row[2], from, true)
                    assert(at, row[2] .. " in order: " .. tip)
                end
            end
            set(n, 20000, 0, 95000, 130000)
            n.db.minimap.show = true
            n.MinimapButton.Refresh()
            local tip = tooltip(e, e.HIVEFarmMinimapButton)
            for _, amount in ipairs({ "2g 00s 00c", "-13g 00s 00c", "9g 50s 00c", "-1g 50s 00c*" }) do
                assert(tip:find(amount, 1, true), amount .. " at the minimap: " .. tip)
            end
        end
    end)

    test("Stats tiles add up with costs and name them even while a price is missing", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.db.prices.deductConsumables = true
            n.Window.Show("stats")
            local p = find(e, "colHeads")
            for i, case in ipairs(CASES) do
                -- Stats adds loot up from items and earlier sessions, not from the session's sums.
                local lt = n.db.lifetime
                lt.rawCopper, lt.vendorCopper, lt.ahEstCopper, lt.repairCopper, lt.consumableCopper = unpack(case)
                lt.pendingCount = i % 2
                n.Emit("TRACKER_UPDATED")
                local sub, costs = p.kpis[1].sub:GetText(), 0
                if (case[4] + case[5]) > 0 then
                    local named = sub:match("^%-(.*) %a+$")
                    assert(named, "costs named: " .. sub)
                    costs = copper(named)
                    -- Too small to matter next to whole gold, named all the same.
                    if costs < 10000 and not p.kpis[1]:GetText():find("[sc]") then costs = 0 end
                end
                eq(copper(p.kpis[2]:GetText()) + copper(p.kpis[3]:GetText()) - costs, copper(p.kpis[1]:GetText()),
                    ("%s case %d: %s + %s, %s = %s"):format(locale, i, p.kpis[2]:GetText(), p.kpis[3]:GetText(),
                        sub, p.kpis[1]:GetText()))
                if case[3] >= 1000000 then assert(p.kpis[3]:GetText() ~= "0g", "the estimate is part of the sum") end
                eq(p.kpis[3].sub:GetText():find(n.L.PRICE_PENDING, 1, true) ~= nil, i % 2 == 1)
            end
        end
    end)

    test("Small balances stay signed and the displayed repair bill never absorbs rounding", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.db.prices.deductRepairs = true
            n.Tracker.StartSession()
            e.state.now = e.state.now + 3600
            for _, c in ipairs({ { 10000, 10020 }, { 10000000, 10005000 }, { 10000000, 100 }, { 10000, 9980 } }) do
                set(n, c[1], 0, 0, c[2])
                for _, tab in ipairs({ "session", "stats" }) do
                    n.Window.Show(tab)
                    local page = find(e, tab == "session" and "slotRows" or "colHeads")
                    local kpi = page.kpis[tab == "session" and 2 or 1]
                    eq(copper(kpi:GetText()), c[1] - c[2], tab)
                    eq(copper(kpi.sub:GetText()), -c[2], tab)
                end
            end
        end
    end)

    test("Session tiles keep received, net and costs aligned and show the short received subtitle", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.db.prices.deductConsumables = true
            n.Tracker.StartSession()
            n.Window.Show("session")
            local p = find(e, "slotRows")
            for i, case in ipairs(CASES) do
                set(n, unpack(case))
                local net = p.kpis[2]:GetText():gsub("%*", "")
                local named, costs = p.kpis[2].sub:GetText():match("^%-(.*) %a+$"), 0
                if (case[4] + case[5]) > 0 then
                    costs = copper(named)
                    if costs < 10000 and not net:find("[sc]") then costs = 0 end
                end
                local st = n.Tracker.GetStats()
                eq(st.receivedCopper + st.unsoldCopper - st.deductedCosts, st.net, locale .. " exact case " .. i)
                eq(p.kpis[3].sub:GetText(), st.receivedCopper > 0 and n.L.KPI_RECEIVED_SUB or "", locale .. " case " .. i)
                local _, _, unsold, _, precision = n.UI.FitTiles(st.receivedCopper, st.unsoldCopper, st.deductedCosts, math.abs(st.net) >= 1000000)
                eq(copper(p.kpis[3]:GetText()) + copper(n.UI.PartText(unsold, precision)) - costs, copper(net), ("%s case %d: %s + %s - %d = %s"):format(
                    locale, i, p.kpis[3]:GetText(), n.UI.PartText(unsold, precision), costs, net))
            end
        end
    end)

    test("Received names sales of filtered loot, which are not part of the value", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            n.Tracker.StartSession()
            n.Window.Show("session")
            local p = find(e, "slotRows")
            n.db.session.salesCopper = 50000
            set(n, 90000, 0, 0, 20000)
            eq(p.kpis[2]:GetText(), "7g 00s")
            eq(p.kpis[3]:GetText(), "14g 00s", "all the money that came in")
            eq(p.kpis[3].sub:GetText(), n.L.GOLD_EXCLUDED_SHORT:format("5g 00s"), "14g less 5g and 2g costs is 7g")
        end
    end)

    test("A refusal at a door we had been through before takes back only the session", function()
        local function again(act)
            local e, n = boot({ locale = "deDE" })
            local function go(inside)
                e.state.inInstance, e.state.instanceType = inside, inside and "party" or "none"
                e.state.instanceID, e.state.instanceName = inside and 209 or 0, inside and "Zul'Farrak" or ""
                e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
            end
            go(true)
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 300
            go(false)
            n.Tracker.ResetSession(false)
            n.db.hud.autoStart = true
            e.state.now = e.state.now + 30
            local rows = #n.db.lockouts
            go(true)
            eq(n.db.session.running, true)
            e.state.now = e.state.now + (act == "late" and 60 or 2)
            if act == "pull" then e.FireEvent("PLAYER_REGEN_DISABLED") end
            if act == "loot" then e.FireEvent("CHAT_MSG_MONEY", "Ihr erbeutet 1 Silber.") end
            if act == "start" then n.HandleSlash("start") end
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            eq(n.db.session.running, act ~= "none", act)
            eq(#n.db.lockouts, rows, act .. ": the earlier visit still counts once")
            go(false)
            eq(n.db.session.running, false, act .. " outside")
            eq(n.db.session.autoPauseReason, act ~= "none" and "outside" or nil, act .. " waits outside")
        end
        for _, act in ipairs({ "none", "pull", "loot", "start", "late" }) do again(act) end
    end)

    test("A past session's tooltip lists its costs and what was left", function()
        local e, n = boot({ locale = "deDE" })
        n.Tracker.StartSession()
        e.state.now = e.state.now + 1200
        set(n, 100000, 0, 50000, 40000)
        n.Tracker.ResetSession()
        n.Window.Show("stats")
        local p = find(e, "colHeads")
        p.SetView("log")
        eq(p.rows[1].val:GetText(), "11g 00s")
        local tip = tooltip(e, p.rows[1])
        assert(tip:find("Sicheres Gold 10g 00s 00c", 1, true), tip)
        assert(tip:find("Reparatur -4g 00s 00c", 1, true), tip)
        assert(tip:find("Netto 11g 00s 00c*", 1, true), tip)
    end)

    test("A refused entrance leaves a session alone once the player pressed Start", function()
        local function enter(e, n, resting)
            n.db.hud.autoStart = true
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            eq(n.db.session.running, true)
            e.state.now = e.state.now + 2
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = false, "none", 0, ""
            e.state.resting = resting
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        end
        for _, press in ipairs({ "button", "slash" }) do
            local e, n = boot({ locale = "deDE" })
            enter(e, n, true)
            eq(n.db.session.autoPauseReason, "resting")
            local session = n.db.session
            if press == "button" then n.Tracker.TogglePause() else n.HandleSlash("start") end
            eq(n.db.session.running, true)
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.db.session, session, press .. ": the player's own start stays")
        end
        -- Rest and AFK pausing and resuming on their own is still the automatic session.
        local e, n = boot({ locale = "deDE" })
        enter(e, n, true)
        e.state.resting = false
        e.FireEvent("PLAYER_UPDATE_RESTING")
        eq(n.db.session.autoPauseReason, "outside")
        e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
        eq(n.db.session.running, false)
        eq(n.db.session.startedAt, nil)
        eq(#n.db.runHistory, 0, "no run is left behind")
        -- A click keeps it, loot outside doesn't belong to it.
        for _, act in ipairs({ "loot", "pause" }) do
            e, n = boot({ locale = "deDE" })
            enter(e, n, false)
            local session = n.db.session
            if act == "loot" then e.FireEvent("CHAT_MSG_MONEY", "Ihr erbeutet 1 Silber.") else n.Tracker.TogglePause() end
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            -- Silver from the open world never reached the waiting session, so nothing of it is lost.
            if act == "loot" then eq(session.rawCopper, 0); eq(n.db.session.startedAt, nil) else eq(n.db.session, session, act) end
            eq(n.db.session.running, act == "pause", "a click outside goes on")
        end
    end)

    test("The HUD notices a rescaled UI on its next tick, with no event for it", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        n.HUD.Refresh()
        local headers, orig = 0, n.Media.SetHeader
        n.Media.SetHeader = function(...) headers = headers + 1; return orig(...) end
        n.HUD.Refresh(true)
        eq(headers, 0, "a quiet tick rebuilds nothing")
        local root = e.HIVEFarmHUD
        local scale = root:GetEffectiveScale()
        root.GetEffectiveScale = function() return scale * 0.8 end
        n.HUD.Refresh(true)
        assert(headers > 0, "the logo is laid out for the new scale")
    end)

    test("Prices selective retry eviction, pre-broker caching, broker scope memo and zero-alloc event scopes", function()
        -- 1. Selective retry eviction keeps valid cached quotes warm while evicting retryAt entries
        do
            local e, n = boot({ locale = "enUS" })
            local linkA = "|cffffffff|Hitem:51001::::::::60:::::::|h[Silk Cloth]|h|r"
            local linkB = "|cffffffff|Hitem:51002::::::::60:::::::|h[Rare Herb]|h|r"
            local linkC = "|cffffffff|Hitem:51003::::::::60:::::::|h[Cold Drop]|h|r"
            e.state.items[51001] = { id = 51001, name = "Silk Cloth", link = linkA, quality = 1, sellPrice = 100, bindType = 0, classID = 7 }
            e.state.items[51002] = { id = 51002, name = "Rare Herb", link = linkB, quality = 1, sellPrice = 100, bindType = 0, classID = 7 }
            local callsA, callsB, priceB = 0, 0, nil
            e.TSM_API = {
                ToItemString = function(l) return "i:" .. l:match("item:(%d+)") end,
                GetCustomPriceValue = function(src, itemStr)
                    if src ~= "DBMinBuyout" then return nil end
                    if itemStr == "i:51001" then callsA = callsA + 1; return 10000 end
                    if itemStr == "i:51002" then callsB = callsB + 1; return priceB end
                end,
            }
            n.Prices.InvalidateCache()
            n.Tracker.StartSession()
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(linkA))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(linkB))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(linkC))
            eq(callsA, 1)
            eq(callsB, 1)
            priceB = 20000
            e.state.items[51003] = { id = 51003, name = "Cold Drop", link = linkC, quality = 1, sellPrice = 100, bindType = 0, classID = 7 }
            local revBefore = n.Prices.PriceRevision()
            e.FireEvent("ITEM_DATA_LOAD_RESULT", 51003, true)
            eq(n.Prices.PriceRevision(), revBefore, "selective retry eviction does not bump revision")
            -- Valid item A stays cached; retry item B is evicted and re-queried
            eq(n.Prices.GetQuote(linkA, 51001).value, 9500)
            eq(callsA, 1, "valid cached quote survives ITEM_DATA_LOAD_RESULT")
            eq(n.Prices.GetQuote(linkB, 51002).value, 19000)
            eq(callsB, 2, "retryAt entry is evicted and picks up ready source")
            -- Second selective call when no retry entries exist is a no-op
            n.Prices.InvalidateRetryCache()
            eq(n.Prices.GetQuote(linkB, 51002).value, 19000)
            eq(callsB, 2)
        end

        -- 2. BootyBayBroker: quotes resolved before bbb cache persistently; bbb quotes cache per event scope only
        do
            local tsmCalls, readyCalls, bbbCalls = 0, 0, 0
            local bbbReady, bbbPrice = true, 30000
            local api = {
                VERSION = 1,
                PricesReady = function() readyCalls = readyCalls + 1; return bbbReady end,
                GetItemPrice = function() bbbCalls = bbbCalls + 1; return bbbPrice, "scan", 10 end,
            }
            local e, n = boot({ locale = "enUS", globals = { BootyBayBrokerAPI = api } })
            local linkTSM = "|cffffffff|Hitem:51011::::::::60:::::::|h[Mageweave]|h|r"
            local linkBBB = "|cffffffff|Hitem:51012::::::::60:::::::|h[Broker Item]|h|r"
            e.state.items[51011] = { id = 51011, name = "Mageweave", link = linkTSM, quality = 1, sellPrice = 100, bindType = 0, classID = 7 }
            e.state.items[51012] = { id = 51012, name = "Broker Item", link = linkBBB, quality = 1, sellPrice = 100, bindType = 0, classID = 7 }
            e.TSM_API = {
                ToItemString = function(l) return "i:" .. l:match("item:(%d+)") end,
                GetCustomPriceValue = function(src, itemStr)
                    if src ~= "DBMinBuyout" then return nil end
                    if itemStr == "i:51011" then tsmCalls = tsmCalls + 1; return 10000 end
                end,
            }
            n.Prices.InvalidateCache()
            readyCalls, bbbCalls = 0, 0
            -- Quote from TSM (#1, before bbb #8) caches persistently across scopes
            eq(n.Prices.GetQuote(linkTSM, 51011).value, 9500)
            eq(n.Prices.GetQuote(linkTSM, 51011).value, 9500)
            eq(tsmCalls, 1, "pre-broker fresh quote is persistently cached")
            eq(readyCalls, 0, "pre-broker hit never polls broker PricesReady")
            -- Quote falling through to BBB caches within a single event scope and memoizes PricesReady
            readyCalls, bbbCalls = 0, 0
            n.Prices.BeginEventScope()
            eq(n.Prices.GetQuote(linkBBB, 51012).value, 28500)
            eq(n.Prices.GetQuote(linkBBB, 51012).value, 28500)
            eq(readyCalls, 1, "PricesReady memoized once within event scope")
            eq(bbbCalls, 1, "BBB quote reused within event scope")
            n.Prices.EndEventScope()
            -- Outside/after event scope, live PricesReady=false is respected immediately
            bbbReady = false
            eq(n.Prices.GetQuote(linkBBB, 51012).source, "VND", "BBB quote never persists past event scope")
            bbbReady, bbbPrice = true, 40000
            eq(n.Prices.GetQuote(linkBBB, 51012).value, 38000, "live BBB update visible outside scope")
        end

        -- 3. Zero-alloc BeginEventScope / EndEventScope when untouched
        do
            local _, n = boot()
            n.Prices.BeginEventScope()
            n.Prices.EndEventScope()
            collectgarbage("collect")
            collectgarbage("stop")
            local before = collectgarbage("count")
            for _ = 1, 200 do
                n.Prices.BeginEventScope()
                n.Prices.EndEventScope()
            end
            local delta = collectgarbage("count") - before
            collectgarbage("restart")
            eq(delta, 0, "untouched event scopes allocate 0 bytes")
        end
    end)

    test("Consumable and ammo diffs reuse buffers, emit money reason and item-load bursts coalesce SESSION_ITEMS_CHANGED", function()
        -- 1. Ammo (classID 6) deduction emits reason="money", preserves spotLoot, and reuses double buffers
        do
            local e, n = boot({ locale = "enUS", skipWorld = true })
            local arrow = "|cffffffff|Hitem:11285::::::::60:::::::|h[Jagged Arrow]|h|r"
            e.state.items[11285] = { id = 11285, name = "Jagged Arrow", link = arrow, quality = 1, sellPrice = 5, bindType = 0, classID = 6 }
            e.state.bags[0] = { slots = 16, bagType = 0, items = { { itemID = 11285, stackCount = 200, hyperlink = arrow } } }
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            n.db.prices.deductConsumables = true
            n.Tracker.StartSession()
            e.FireEvent("BAG_UPDATE_DELAYED")
            local reasons = {}
            n.On("TRACKER_UPDATED", function(reason) reasons[#reasons + 1] = reason or "nil" end)
            n.Tracker.GetLifetimeStats(e.state.now, false, "gph", true)
            local spotLoot = n.TrackerState.perf.spotLoot
            e.state.bags[0].items[1].stackCount = 180
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 100)
            eq(reasons[#reasons], "money")
            assert(n.TrackerState.perf.spotLoot == spotLoot, "money reason keeps spotLoot cache intact")
            e.state.bags[0].items[1].stackCount = 160
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Tracker.GetStats().consumableCopper, 200)
        end

        -- 2. Burst of 20 cold ITEM_DATA_LOAD_RESULT events coalesces SESSION_ITEMS_CHANGED to a single deferred emit
        do
            local e, n = boot({ locale = "enUS" })
            n.Tracker.StartSession()
            for id = 52001, 52020 do
                local l = ("|cff1eff00|Hitem:%d::::::::60:::::::|h[Gear %d]|h|r"):format(id, id)
                n.Tracker.AddLootedItem(l, id, 1)
                e.state.items[id] = { id = id, name = "Gear " .. id, link = l, quality = 2, sellPrice = 500, bindType = 2, classID = 4 }
            end
            local emits, firstTimer = 0, #e.state.timers + 1
            n.On("SESSION_ITEMS_CHANGED", function() emits = emits + 1 end)
            for id = 52001, 52020 do e.FireEvent("ITEM_DATA_LOAD_RESULT", id, true) end
            eq(emits, 0, "unapproved burst defers SESSION_ITEMS_CHANGED to next frame")
            for i = firstTimer, #e.state.timers do
                if e.state.timers[i].delay == 0 then e.state.timers[i].cb() end
            end
            eq(emits, 1, "20 cold item loads coalesce into 1 SESSION_ITEMS_CHANGED")
        end
    end)
end
