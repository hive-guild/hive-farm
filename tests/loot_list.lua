-- loot_list.lua: the HUD loot list with one row per item, both orders, fresh drops, the rest as a sum and its tooltip.
return function(test, eq, boot)
    local ITEMS = {
        { 14047, "Runecloth", 1, 1000 }, { 4338, "Mageweave Cloth", 1, 900 }, { 14344, "Large Brilliant Shard", 3, 36000 },
        { 12364, "Huge Emerald", 3, 42000 }, { 4306, "Silk Cloth", 1, 300 }, { 9999, "Broken Fang", 0, 2150 },
        { 7973, "Big-mouth Clam", 1, 0 },
    }

    local function find(e, field)
        for _, f in ipairs(e.state.frames) do if f[field] then return f end end
    end

    local function setup(opts)
        local e, n = boot(opts)
        for _, d in ipairs(ITEMS) do
            e.state.items[d[1]] = { id = d[1], name = d[2], quality = d[3], sellPrice = d[4], icon = 130000 + d[1],
                bindType = 0, classID = 7, link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[%s]|h|r"):format(d[1], d[2]) }
        end
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        local function flush()
            local i = 1
            while i <= #e.state.timers do
                local t = e.state.timers[i]
                if t.delay == 0 and not t.done then t.done = true; t.cb() end
                i = i + 1
            end
        end
        local function loot(id, qty, later)
            e.state.now = e.state.now + (later or 0)
            local link = e.state.items[id].link
            e.FireEvent("CHAT_MSG_LOOT", qty and qty > 1 and e.LOOT_ITEM_SELF_MULTIPLE:format(link, qty)
                or e.LOOT_ITEM_SELF:format(link))
            flush()
        end
        local tile = find(e, "lootBlock")
        local function names()
            local out = {}
            for _, r in ipairs(tile.lootRows) do if r:IsShown() then out[#out + 1] = r.name:GetText() end end
            return table.concat(out, ", ")
        end
        -- Ends the highlight the way the game does: the time passes, then the timer fires.
        local function settle()
            e.state.now = e.state.now + 6
            local due = {}
            for i, t in ipairs(e.state.timers) do due[i] = t end
            for _, t in ipairs(due) do
                if t.delay >= 1 and t.delay <= 5 and not t.done then t.done = true; t.cb() end
            end
        end
        return e, n, tile, loot, names, settle
    end

    test("Session loot can follow the newest drop without changing HUD order or stale item actions", function()
        local e, n, tile, loot = setup()
        n.Window.Show("session")
        local page = find(e, "slotRows")
        local btn = page.lootSortBtn
        eq(btn:IsShown(), false)
        loot(14344, 2)
        n.Window.Refresh()
        eq(btn:IsShown(), false)
        loot(14047, 1, 1)
        n.Window.Refresh()
        eq(btn:IsShown(), true)
        eq(page.lootRows[1].qty:GetText(), "×2")
        eq(page.lootRows[1].name:GetText(), "Large Brilliant Shard")
        btn._scripts.OnEnter(btn)
        btn:Click()
        eq(page.lootRows[1].name:GetText(), "Runecloth")
        eq(btn.label:GetText(), n.L.LOOT_BY_LATEST)
        eq(tile.lootRows[1].name:GetText(), "Large Brilliant Shard")
        eq(n.db.hud.lootSort, "value")
        loot(4338, 3, 1)
        n.Window.Refresh()
        eq(page.lootRows[1].name:GetText(), "Mageweave Cloth")
        eq(page.lootRows[1].qty:GetText(), "×3")
        btn:Click()
        eq(page.lootRows[1].name:GetText(), "Large Brilliant Shard")
        eq(btn.label:GetText(), n.L.LOOT_BY_VALUE)
        btn._scripts.OnLeave(btn)
    end)

    test("The HUD loot list adds the same item up in one row, most valuable first", function()
        local _, n, tile, loot, names, settle = setup()
        loot(14047, 4); loot(4338, 3); loot(14047, 2); loot(9999, 1); loot(14047, 5)
        settle()
        eq(names(), "Runecloth, Mageweave Cloth, Broken Fang")
        eq(tile.lootRows[1].qty:GetText(), "×11")
        eq(tile.lootRows[1].val:GetText(), n.FormatGold(11000, true), "the value counts all of them")
        eq(tile.lootFoot:IsShown(), false, "nothing is hidden")
        loot(14344)
        settle()
        eq(names(), "Large Brilliant Shard, Runecloth, Mageweave Cloth")
    end)

    test("One click switches the loot list to the newest drops and the choice reaches the settings", function()
        for _, locale in ipairs({ "enUS", "deDE" }) do
            local e, n, tile, loot, names, settle = setup({ locale = locale })
            local L = n.L
            loot(14344); loot(14047, 4, 5); loot(4338, 1, 5); loot(4306, 2)
            settle()
            eq(tile.lootSortBtn.ico._farmGlyph, "sort-value")
            eq(names(), "Large Brilliant Shard, Runecloth, Mageweave Cloth")
            tile.lootSortBtn:Click()
            eq(n.db.hud.lootSort, "latest")
            eq(tile.lootSortBtn.ico._farmGlyph, "sort-latest")
            eq(e.GameTooltip.lines[1], L.LOOT_BY_LATEST, "the tooltip names the order")
            eq(names(), "Silk Cloth, Mageweave Cloth, Runecloth", "same second: the later drop leads")
            assert(table.concat(e.GameTooltip.lines, "\n"):find(L.LOOT_SORT_TO_VALUE, 1, true))
            loot(14344, 1, 5)
            eq(names(), "Large Brilliant Shard, Silk Cloth, Mageweave Cloth", "an item moves up when it drops again")
            n.Window.Show("hud")
            local page = find(e, "tLoot")
            eq(page.sortSeg, nil, "sort order lives on the HUD, not duplicated in Options")
            tile.lootSortBtn:Click()
            eq(n.db.hud.lootSort, "value")
            eq(names(), "Large Brilliant Shard, Runecloth, Mageweave Cloth")
            page.tLoot:Click()
            eq(n.db.hud.showLootTicker, false)
            eq(tile.lootBlock:IsShown(), false)
        end
    end)

    test("In combat tooltips, sorting, the long list, the wheel and the cross work while clicks pass through", function()
        local e, n, tile, loot, names, settle = setup()
        for i, id in ipairs({ 14047, 4338, 14344, 12364, 4306, 9999 }) do loot(id, i) end
        settle()
        n.db.hud.lockoutDisplay = "always"
        n.SetGoldGoal(100)
        assert(tile.lockTipHit and tile.resetBtn and tile.goalRow:IsShown())
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        n.HUD.SetMode("micro")
        local micro = find(e, "pipBox")
        n.HUD.SetMode("compact")
        eq(e.HIVEFarmHUD:IsMouseClickEnabled(), false)
        for name, frame in pairs({ gph = tile.gphBlock, run = tile.runBlock, slots = tile.lockTipHit, goal = tile.goalRow,
            reset = tile.resetBtn, row = tile.lootRows[1], microGph = micro.gphHit, microRun = micro.runHit,
            microBags = micro.bagHit, microSlots = micro.pipBox, microReset = micro.resetBtn }) do
            eq(frame:IsMouseMotionEnabled(), true, name .. " shows its tooltip")
            eq(frame:IsMouseClickEnabled(), false, name .. " leaves clicks to the game")
        end
        for name, frame in pairs({ sort = tile.lootSortBtn, more = tile.lootExpandBtn, close = tile.closeBtn,
            microClose = micro.closeBtn }) do eq(frame:IsMouseClickEnabled(), true, name) end
        eq(tile.lootBlock:IsMouseWheelEnabled(), true)

        local row = tile.lootRows[1]
        row._scripts.OnEnter(row)
        eq(e.GameTooltip:IsOwned(row), true)
        eq(e.GameTooltip.lines[1], row._item.link)
        loot(row._item.id)
        eq(e.GameTooltip:IsOwned(row), true, "a drop mid-fight keeps it open")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(e.GameTooltip:IsOwned(row), true, "and so does the end of the fight")
        eq(row:IsMouseClickEnabled(), true)
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        row._scripts.OnLeave(row)
        eq(e.GameTooltip:IsOwned(row), false, "it closes when the mouse leaves")

        settle()
        local before = names()
        tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, -1)
        assert(names() ~= before, "the wheel scrolls")
        tile.lootSortBtn:Click()
        eq(n.db.hud.lootSort, "latest")
        tile.lootExpandBtn:Click()
        eq(tile.lootRows[6]:IsShown(), true)
        tile.closeBtn:Click()
        eq(n.db.hud.shown, false)
        eq(e.HIVEFarmHUD:IsShown(), false)
    end)

    test("The hidden rest of the loot list shows its count and value, and both parts make up all loot", function()
        local e, n, tile, loot, _, settle = setup()
        for i, id in ipairs({ 14047, 4338, 14344, 12364, 4306, 9999 }) do loot(id, i) end
        settle()
        local all, shown = 0, 0
        for _, it in ipairs(n.Tracker.GetSortedItems()) do all = all + it.totalValue end
        for i = 1, 3 do shown = shown + tile.lootRows[i]._item.totalValue end
        eq(all, n.db.session.itemCopper)
        eq(tile.lootExpandBtn.lbl:GetText(), n.L.LOOT_MORE_N:format(3) .. " · " .. n.FormatGold(all - shown, true))
        tile.lootExpandBtn._scripts.OnClick(tile.lootExpandBtn)
        eq(tile.lootExpandBtn.lbl:GetText(), n.L.LOOT_LESS)
        tile.lootExpandBtn._scripts.OnClick(tile.lootExpandBtn)
        -- Worthless leftovers need no sum
        assert(n.Tracker.SetItemRule("item:4306:0", 4306, "custom", 0, false, e.state.items[4306].link))
        for _, id in ipairs({ 14047, 4338 }) do n.Tracker.RemoveItem("item:" .. id .. ":0") end
        eq(tile.lootExpandBtn.lbl:GetText(), n.L.LOOT_MORE_N:format(1))
    end)

    test("A fresh drop lights up with its amount and takes the last row for a moment when it sits further down", function()
        local e, n, tile, loot, names, settle = setup()
        loot(14344, 2); loot(12364); loot(14047, 9); loot(4338, 5)
        settle()
        local quiet = "Large Brilliant Shard, Huge Emerald, Runecloth"
        eq(names(), quiet)
        for _, r in ipairs(tile.lootRows) do eq(r.add:IsShown(), false); eq(r.glow:IsShown(), false) end
        loot(14344); loot(14344)
        eq(tile.lootRows[1].add:GetText(), "(+2)", "drops within the moment add up")
        eq(tile.lootRows[1].glow:IsShown(), true)
        loot(4338, 3)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Mageweave Cloth")
        eq(tile.lootRows[3].add:GetText(), "(+3)")
        eq(tile.lootRows[3].qty:GetText(), "×8")
        assert(tile.lootExpandBtn.lbl:GetText():find(n.FormatGold(9000, true), 1, true), "the rest now holds the cloth above it")
        loot(4306)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Mageweave Cloth", "the better drop keeps the row")
        settle()
        eq(names(), quiet)
        eq(tile.lootRows[1].add:IsShown(), false)
        -- Never swap the row the mouse is on
        tile.lootRows[3]._mouseOver = true
        loot(4338, 1)
        eq(names(), quiet)
        tile.lootRows[3]._mouseOver = false
        settle()
        -- A borrowed row stays under the mouse, past the highlight too, and goes back when the mouse leaves
        loot(4306)
        local last = tile.lootRows[3]
        local borrowed = "Large Brilliant Shard, Huge Emerald, Silk Cloth"
        eq(names(), borrowed)
        last._mouseOver = true
        last._scripts.OnEnter(last)
        loot(9999)
        eq(names(), borrowed, "a better drop doesn't push it away")
        settle()
        eq(names(), borrowed)
        eq(e.GameTooltip.lines[1], e.state.items[4306].link)
        eq(last.add:IsShown(), false)
        last._mouseOver = false
        last._scripts.OnLeave(last)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Broken Fang", "the drop that had to wait gets its moment")
        settle()
        eq(names(), quiet)
        -- In combat the row under the mouse stays as well, its tooltip is open
        loot(4306)
        last._mouseOver = true
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        loot(9999)
        eq(names(), borrowed)
        e.state.combat = false
        last._mouseOver = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        settle()
        -- A late timer never adds an old drop to a new one
        loot(4338, 1)
        loot(4338, 2, 30)
        eq(tile.lootRows[3].add:GetText(), "(+2)")
        settle()
        -- A new session forgets the highlight
        loot(4338, 1)
        n.Tracker.ResetSession(false)
        n.Tracker.StartSession()
        loot(4338, 2)
        eq(names(), "Mageweave Cloth")
        eq(tile.lootRows[1].add:IsShown(), false, "a first stack has only one count")
        eq(tile.lootRows[1].qty:GetText(), "×2")
        eq(tile.lootRows[1].glow:IsShown(), true)
        settle()
        -- No timers for a list nobody sees
        n.HUD.SetMode("micro")
        local timers = #e.state.timers
        loot(4338, 1)
        for i = timers + 1, #e.state.timers do assert(e.state.timers[i].delay ~= 5, "no highlight timer in the micro bar") end
        n.HUD.SetMode("compact")
        eq(tile.lootRows[1].add:IsShown(), false)
    end)

    test("New releases a highlighted last row even with the HUD hidden", function()
        local _, n, tile, loot, _, settle = setup()
        loot(14344, 2); loot(12364); loot(14047, 9)
        settle()
        loot(4306)
        local row = tile.lootRows[3]
        eq(row._item.id, 4306)
        eq(row._glowItem, row._item)
        eq(tile._lootPinned, row._item)
        local weak = setmetatable({ row._item }, { __mode = "v" })
        n.HUD.SetShown(false)
        n.Tracker.ResetSession(false)
        collectgarbage("collect")
        eq(next(weak), nil)
    end)

    test("A cheap drop never pushes a better fresh one out of the last row", function()
        local _, _, tile, loot, names, settle = setup()
        loot(14344, 2); loot(12364); loot(14047, 9)
        settle()
        loot(14047, 4); loot(4306)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Runecloth")
        eq(tile.lootRows[3].add:GetText(), "(+4)")
        loot(4338, 8)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Mageweave Cloth", "8 cloth are worth more than 4")
    end)

    test("A scrolled loot list stays in place when its top item drops again", function()
        for _, order in ipairs({ "value", "latest" }) do
            local e, n, tile, loot, names, settle = setup()
            n.db.hud.lootSort = order
            for i = 1, 10 do
                local id = 6000 + i
                e.state.items[id] = { id = id, name = "Item" .. i, quality = 1, sellPrice = 1000 * (11 - i), icon = 1, bindType = 0,
                    classID = 7, link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Item%d]|h|r"):format(id, i) }
            end
            for i = 10, 1, -1 do loot(6000 + i, 1, 1) end
            settle()
            local function scroll(d) tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, d) end
            for _ = 1, 5 do scroll(-1) end
            eq(names(), "Item6, Item7, Item8")
            loot(6006, 9)
            eq(names(), "Item5, Item7, Item8", order .. ": the rows around it stay")
            loot(6001)
            eq(names(), "Item5, Item7, Item8")
            scroll(-1)
            eq(names(), "Item7, Item8, Item9", "the wheel still moves it")
            for _ = 1, 9 do scroll(1) end
            eq(tile.lootRows[1]._item, (order == "latest" and n.Tracker.GetLatestItems() or n.Tracker.GetSortedItems())[1])
        end
    end)

    local function many(e, loot, count)
        for i = 1, count do
            local id = 6200 + i
            e.state.items[id] = { id = id, name = "Item" .. i, quality = 1, sellPrice = 1000 * (count + 1 - i), icon = 1,
                bindType = 0, classID = 7, link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Item%d]|h|r"):format(id, i) }
        end
        for i = 1, count do loot(6200 + i, 1, 1) end
    end

    test("A burst picks the same fresh item as a complete search through changing stacks and prices", function()
        local e, n, tile, loot, _, settle = setup()
        many(e, loot, 50)
        settle()
        local recent = {}
        n.On("LOOT_ADDED", function(entry, qty)
            local prev = recent[entry]
            local count = prev and prev.untilAt > e.state.now and prev.qty or 0
            recent[entry] = { qty = count + qty, untilAt = e.state.now + 5 }
        end)
        local function check(step)
            local list = n.Tracker.GetSortedItems()
            local last = n.db.hud.lootLines or 3
            local best, value = list[last], -1
            for i = last, #list do
                local it = list[i]
                local d = recent[it]
                if d and d.untilAt > e.state.now and d.qty * it.unitValue > value then
                    best, value = it, d.qty * it.unitValue
                end
            end
            eq(tile.lootRows[last]._item, best, "fresh choice after edit " .. step)
        end
        for i = 1, 500 do
            local id = 6201 + i * 19 % 50
            if i % 29 == 0 then
                n.db.hud.lootLines = 1 + i % 5
                n.HUD.Refresh()
            elseif i % 13 == 0 then
                assert(n.Tracker.SetItemRule("item:" .. id .. ":0", id, "custom", i * 17 % 31 * 1000, false, e.state.items[id].link))
            elseif i % 23 == 0 then
                n.Tracker.RemoveItem("item:" .. id .. ":0")
            else
                loot(id, i * 11 % 7 + 1, i % 17 == 0 and 1 or 0)
            end
            check(i)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("Scrolling back with the mouse on the last row shows every row again", function()
        for _, order in ipairs({ "value", "latest" }) do
            local e, n, tile, loot, names, settle = setup()
            n.db.hud.lootSort = order
            many(e, loot, 6)
            settle()
            local top = names()
            local function scroll(d) tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, d) end
            tile.lootRows[3]._mouseOver = true
            scroll(-1); scroll(-1); scroll(1); scroll(1)
            eq(names(), top, order)
            n.HUD.Refresh()
            eq(names(), top, order)
        end
    end)

    test("A drop from further down waits for the mouse to leave the last row, then lights up in full", function()
        local e, n, tile, loot, names, settle = setup()
        loot(14344, 2); loot(12364); loot(14047, 9); loot(4338, 2)
        settle()
        local quiet, last = names(), tile.lootRows[3]
        last._mouseOver = true
        last._scripts.OnEnter(last)
        loot(4338)
        settle()
        loot(4338)
        settle(); settle()
        eq(names(), quiet, "the row under the mouse stays")
        last._mouseOver = false
        last._scripts.OnLeave(last)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Mageweave Cloth")
        eq(last.add:GetText(), "(+2)", "both drops from the meantime")
        e.state.now = e.state.now + 4
        n.HUD.Refresh()
        eq(last.add:IsShown(), true, "a full moment, not the leftovers")
        settle()
        eq(names(), quiet)
        -- Taken off the list in the meantime: nothing is left to wait for
        last._mouseOver = true
        last._scripts.OnEnter(last)
        loot(4338)
        n.Tracker.RemoveItem("item:4338:0")
        settle()
        local timers = #e.state.timers
        settle()
        eq(#e.state.timers, timers, "no timer keeps running")
    end)

    test("A new price for the top item doesn't carry a scrolled loot list along", function()
        local e, n, tile, loot, names, settle = setup()
        many(e, loot, 10)
        settle()
        for _ = 1, 2 do tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, -1) end
        eq(names(), "Item3, Item4, Item5")
        assert(n.Tracker.SetItemRule("item:6203:0", 6203, "custom", 0, false, e.state.items[6203].link))
        eq(names(), "Item2, Item4, Item5", "ignored, it leaves for the end alone")
        assert(n.Tracker.SetItemRule("item:6203:0", 6203, "custom", 999999, false, e.state.items[6203].link))
        eq(names(), "Item2, Item4, Item5", "and for the top alone")
    end)

    test("With the newest first nothing is borrowed, and a new order starts at its top from the settings too", function()
        local e, n, tile, loot, names, settle = setup()
        many(e, loot, 10)
        n.db.hud.lootSort = "latest"
        n.Emit("HUD_CHANGED")
        eq(names(), "Item10, Item9, Item8", "the valuable fresh ones below stay below")
        settle()
        tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, -1)
        eq(names(), "Item9, Item8, Item7")
        tile.lootSortBtn:Click()
        eq(names(), "Item1, Item2, Item3")
        tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, -1)
        eq(tile.lootExpandBtn.lbl:GetText(), n.L.LOOT_RANGE_FMT:format(2, 4, 10) .. " · " .. n.FormatGold(55000 - 9000 - 8000 - 7000, true),
            "the value stays while scrolling")
        tile.lootSortBtn:Click()
        eq(names(), "Item10, Item9, Item8")
        eq(tile.lootExpandBtn.lbl:GetText():find(n.L.LOOT_MORE_N:format(7), 1, true), 1)
    end)

    test("The expanded loot list adds up what still doesn't fit", function()
        local e, n, tile, loot, _, settle = setup()
        for i = 1, 12 do
            local id = 6100 + i
            e.state.items[id] = { id = id, name = "Item" .. i, quality = 1, sellPrice = 1000 * i, icon = 1, bindType = 0, classID = 7,
                link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Item%d]|h|r"):format(id, i) }
            loot(id)
        end
        settle()
        tile.lootExpandBtn._scripts.OnClick(tile.lootExpandBtn)
        eq(tile.lootExpandBtn.lbl:GetText(), n.L.LOOT_LESS)
        eq(tile.lootRestLbl:IsShown(), true)
        eq(tile.lootRestLbl:GetText(), n.L.LOOT_MORE_N:format(4))
        eq(tile.lootRestVal:GetText(), n.FormatGold(10000, true), "1 + 2 + 3 + 4 of ten silver each")
        tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, -1)
        eq(tile.lootRestLbl:GetText(), n.L.LOOT_HIDDEN_N:format(4), "the most valuable one is above now")
        eq(tile.lootRestVal:GetText(), n.FormatGold(18000, true))
        tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, 1)
        eq(tile.lootRestLbl:GetText(), n.L.LOOT_MORE_N:format(4))
        local tall = tile.lootBlock:GetHeight()
        tile.lootExpandBtn._scripts.OnClick(tile.lootExpandBtn)
        eq(tile.lootRestLbl:IsShown(), false)
        for i = 1, 4 do n.Tracker.RemoveItem("item:" .. (6100 + i) .. ":0") end
        tile.lootExpandBtn._scripts.OnClick(tile.lootExpandBtn)
        eq(tile.lootRestLbl:IsShown(), false, "nothing is left out")
        eq(tile.lootBlock:GetHeight(), tall - 18)
    end)

    test("Open loot tooltips follow disenchant gains, pauses and set protection without stealing another tooltip", function()
        for _, hud in ipairs({ true, false }) do
            local e, n, tile, loot = setup({ locale = "enUS", enchanter = true })
            local tip, bag = e.GameTooltip, { slots = 16, bagType = 0, items = {} }
            e.state.bags[0] = bag
            e.FireEvent("BAG_UPDATE_DELAYED")
            if not hud then n.Window.Show("session") end
            local link = "|cnIQ2:|Hitem:31555::::::::60:::::::|h[Set Ring]|h|r"
            e.state.items[31555] = { id = 31555, name = "Set Ring", link = link, quality = 2,
                itemLevel = 55, sellPrice = 4000, bindType = 2, classID = 4 }
            local materials = 25000
            e.Auctionator = { API = { v1 = {
                GetDisenchantPriceByItemLink = function() return materials end,
                GetAuctionPriceByItemLink = function() return 3000 end,
            } } }
            loot(31555)
            local row = (hud and tile or find(e, "slotRows")).lootRows[1]
            row._mouseOver = true
            row._scripts.OnEnter(row)
            local function expect(gain)
                eq(tip:IsOwned(row), true)
                local lines = table.concat(tip.lines, " ")
                eq(lines:find(n.L.DE_BTN_NAME, 1, true) ~= nil, gain ~= nil, lines)
                if gain then
                    local amount = hud and n.FormatCoins(gain) or n.FormatGold(gain, true)
                    assert(lines:find("+" .. amount, 1, true), lines)
                end
            end
            expect()
            bag.items[1] = { itemID = 31555, stackCount = 1, hyperlink = link, isBound = false }
            e.FireEvent("BAG_UPDATE", 0)
            e.FireEvent("BAG_UPDATE_DELAYED")
            expect(19750)
            materials = 14000
            n.Prices.Refresh()
            expect(9300)
            n.Tracker.PauseSession()
            expect()
            n.Tracker.StartSession()
            expect(9300)
            e.C_Container.GetContainerItemEquipmentSetInfo = function() return true, "Tank" end
            e.FireEvent("EQUIPMENT_SETS_CHANGED")
            e.FireEvent("BAG_UPDATE_DELAYED")
            expect()
            tip:SetOwner(e.UIParent)
            tip:ClearLines()
            tip:SetText("Another addon")
            e.C_Container.GetContainerItemEquipmentSetInfo = function() return false end
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
            row._scripts.OnLeave(row)
            eq(tip:IsOwned(e.UIParent), true)
            eq(tip.lines[1], "Another addon")
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Switching set protection between equally valuable items refreshes the hovered offer", function()
        local e, n, tile, loot = setup({ locale = "enUS", enchanter = true })
        local bag, protected = { slots = 16, bagType = 0, items = {} }, 3
        e.state.bags[0] = bag
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.C_Container.GetContainerItemEquipmentSetInfo = function(_, slot) return slot == protected, "Tank" end
        e.Auctionator = { API = { v1 = {
            GetDisenchantPriceByItemLink = function(_, link) return link:find("31555", 1, true) and 35000 or 25000 end,
            GetAuctionPriceByItemLink = function() return 3000 end,
        } } }
        for slot = 1, 3 do
            local id = 31554 + slot
            local link = ("|cnIQ2:|Hitem:%d::::::::60:::::::|h[Ring %d]|h|r"):format(id, slot)
            e.state.items[id] = { id = id, name = "Ring " .. slot, link = link, quality = 2,
                itemLevel = 55, sellPrice = 4000, bindType = 2, classID = 4 }
            loot(id)
            bag.items[slot] = { itemID = id, stackCount = 1, hyperlink = link, isBound = false }
        end
        e.FireEvent("BAG_UPDATE", 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local row
        for _, r in ipairs(tile.lootRows) do if r._item.id == 31556 then row = r end end
        row._mouseOver = true
        row._scripts.OnEnter(row)
        local function check(second)
            local queue, gain = n.Disenchant.GetQueue()
            eq(#queue, 2)
            eq(gain, 49000)
            eq(queue[1].id, 31555)
            eq(queue[2].id, second)
            local text = table.concat(e.GameTooltip.lines, " ")
            eq(text:find(n.L.DE_BTN_NAME, 1, true) ~= nil, second == 31556, text)
        end
        check(31556)
        local updates = 0
        n.On("DISENCHANT_UPDATED", function() updates = updates + 1 end)
        protected = 2
        e.FireEvent("EQUIPMENT_SETS_CHANGED")
        e.FireEvent("BAG_UPDATE_DELAYED")
        check(31557)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(updates, 1, "identical offers stay quiet")
        eq(next(n.Diagnostics), nil)
    end)

    test("The loot tooltip is WoW's own with value, sum and source under it, and follows new drops", function()
        for _, locale in ipairs({ "enUS", "deDE" }) do
            local e, n, tile, loot = setup({ locale = locale })
            local L, row, tip = n.L, tile.lootRows, e.GameTooltip
            local link, vendorHidden = e.state.items[14047].link, nil
            tip.SetHyperlink = function(self, lnk, _, _, hide) vendorHidden = hide; self:AddLine(lnk) end
            loot(14047, 4)
            row[1]._scripts.OnEnter(row[1])
            local function shows(lines)
                eq(table.concat(tip.lines, "\n"), table.concat(lines, "\n"))
            end
            eq(tip:IsOwned(row[1]), true)
            eq(tip._point[2], row[1], "beside the row")
            eq(tip.suppressAutomaticCompareItem, true, "only this item, whatever the game setting says")
            shows({ link, " ", L.TIP_LOOT_VALUE .. " " .. n.FormatCoins(4000),
                "4 × " .. n.FormatCoins(1000) .. " · " .. L.TIP_LOOT_NOW .. " " .. L.SRC_CHIP_VND })
            eq(vendorHidden, true, "the vendor's price stands there once")
            loot(14047, 1, 130)
            eq(tip.lines[3], L.TIP_LOOT_VALUE .. " " .. n.FormatCoins(5000), "an open tooltip follows the drop")
            e.state.now = e.state.now + 120
            n.LootTip.Refresh()
            eq(tip.lines[4], "5 × " .. n.FormatCoins(1000) .. " · " .. L.TIP_LOOT_MINUTES:format(2) .. " " .. L.SRC_CHIP_VND)
            assert(n.Tracker.SetItemRule("item:14047:0", 14047, "custom", 500, false, link))
            eq(tip.lines[4], "5 × " .. n.FormatCoins(500) .. " · " .. L.TIP_LOOT_MINUTES:format(2) .. " " .. L.RULE_MODE_CUSTOM)
            eq(vendorHidden, false, "another price leaves WoW's own line in place")
            row[1]._scripts.OnLeave(row[1])
            eq(tip:IsOwned(row[1]), false)
            for _, f in ipairs(e.state.frames) do
                assert(not (f._events and f._events.MODIFIER_STATE_CHANGED), "no events while hidden")
            end
            -- A single item needs no sum
            loot(12364)
            row[1]._scripts.OnEnter(row[1])
            eq(tip.lines[1], e.state.items[12364].link)
            eq(tip.lines[4], L.TIP_LOOT_COUNT:format(1) .. " · " .. L.TIP_LOOT_NOW .. " " .. L.SRC_CHIP_VND)
            eq(#tip.lines, 4, "no shortcuts, and no looter with one character")
            -- Hiding the HUD closes it, also without a leave event
            n.HUD.SetShown(false)
            eq(tip:IsOwned(row[1]), false)
        end
    end)

    test("The loot tooltip keeps its lines when WoW builds it again, and leaves every other item tooltip alone", function()
        local e, n, tile, loot = setup()
        local calls, tip = {}, e.GameTooltip
        e.Enum = e.Enum or {}
        e.Enum.TooltipDataType = { Item = 0 }
        e.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) eq(kind, 0); calls[#calls + 1] = fn end }
        local function build(self, link)
            self:ClearLines()
            self:AddLine(link)
            for _, fn in ipairs(calls) do fn(self, {}) end
        end
        tip.SetHyperlink = build
        loot(14047, 4)
        loot(12364)
        local row = tile.lootRows[2]
        for _ = 1, 2 do
            row._scripts.OnEnter(row)
            eq(#calls, 1, "hooked once")
            eq(#tip.lines, 4, "and the lines stand there once")
            row._scripts.OnLeave(row)
        end
        row._scripts.OnEnter(row)
        local before = table.concat(tip.lines, "\n")
        build(tip, row._item.link)
        eq(table.concat(tip.lines, "\n"), before, "item data that comes late doesn't wipe them")
        local other = { AddLine = error, AddDoubleLine = error, IsOwned = function() return true end }
        calls[1](other, {})
        row._scripts.OnLeave(row)
        tip:SetOwner(e.UIParent)
        build(tip, "bag item")
        eq(#tip.lines, 1)
        -- No data for the link: the name stands in, and the lines are there all the same
        tip.SetHyperlink = function(self) self:Hide(); return false end
        row._scripts.OnEnter(row)
        eq(tip:IsOwned(row), true)
        eq(tip.lines[1], row._item.name)
        eq(#tip.lines, 4)
        eq(n.LootTip.IsOwned(row), true)
    end)

    test("The loot tooltip opens on the side with room, whatever scale the HUD has", function()
        local e, _, tile, loot = setup()
        loot(14047, 4)
        local row = tile.lootRows[1]
        e.UIParent.GetWidth = function() return 1000 end
        e.UIParent.GetEffectiveScale = function() return 0.8 end
        for _, case in ipairs({ { 500, 1, "TOPLEFT" }, { 500, 1.5, "TOPRIGHT" }, { 700, 1, "TOPRIGHT" }, { 700, 0.7, "TOPLEFT" } }) do
            row.GetCenter = function() return case[1], 300 end
            row.GetEffectiveScale = function() return 0.8 * case[2] end
            row._scripts.OnEnter(row)
            eq(e.GameTooltip._point[1], case[3], case[1] .. " at " .. case[2])
            row._scripts.OnLeave(row)
        end
    end)

    test("An unknown price stays open in the loot list and in its tooltip instead of showing 0g", function()
        local e, n, tile, loot = setup()
        e.state.items[5555] = nil
        loot(14047, 2)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format("|cffffffff|Hitem:5555::::::::60:::::::|h[Unknown]|h|r"))
        for _, t in ipairs(e.state.timers) do
            if t.delay == 0 and not t.done then t.done = true; t.cb() end
        end
        local row
        for _, r in ipairs(tile.lootRows) do if r:IsShown() and r._item.id == 5555 then row = r end end
        assert(row, "listed")
        eq(row.val:GetText(), "–")
        row._scripts.OnEnter(row)
        local lines = e.GameTooltip.lines
        eq(lines[#lines - 1], n.L.TIP_LOOT_VALUE .. " –")
        assert(lines[#lines]:find(n.L.PRICE_PENDING, 1, true), lines[#lines])
    end)

    test("The right-click menu replaces the loot tooltip", function()
        local e, _, tile, loot = setup()
        loot(14047, 2)
        local row = tile.lootRows[1]
        row._mouseOver = true
        row._scripts.OnEnter(row)
        eq(e.GameTooltip:IsOwned(row), true)
        row._scripts.OnMouseDown(row, "RightButton")
        row._scripts.OnMouseUp(row, "RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), true)
        eq(e.GameTooltip:IsOwned(row), false)
    end)

    -- A client that has not read its font files yet. It refuses the face or takes it and leaves the text blank, a
    -- text is only laid out when another one is written, and a file is only read once a text was written after it
    -- was asked for. Without any font a text is an error.
    local GAME = "Fonts\\FRIZQT__.TTF"
    local function coldClient(refuses, silent)
        local client = { ready = {}, texts = {}, wanted = {} }
        client.hook = function(fs)
            client.texts[#client.texts + 1] = fs
            local function has() return fs._font ~= nil and client.ready[fs._font[1]] == true end
            function fs:SetFont(face, sz, flags)
                self._asked = face
                if refuses and not client.ready[face] then return false end
                self._font, self._object = { face, sz, flags }, nil
                return true
            end
            function fs:SetFontObject() self._font, self._object = { GAME, 12, "" }, true end
            function fs:GetFont()
                if not self._font or (silent and not self._object and not has()) then return nil end
                return self._font[1], self._font[2], self._font[3]
            end
            function fs:SetText(text)
                text = tostring(text or "")
                if self._asked and text ~= "" then client.wanted[self._asked] = true end
                if not self:GetFont() then error("FontString:SetText(): Font not set", 2) end
                if text == self._text then return end
                self._text, self._drawn = text, has()
            end
            function fs:GetStringWidth() return self._drawn and #self._text * 7 or 0 end
            fs.GetUnboundedStringWidth = fs.GetStringWidth
        end
        return client
    end
    local CLIENTS = { { "takes the face", false, false }, { "takes it without a font", false, true }, { "refuses it", true, true } }

    -- Three items of a paused session, saved and loaded again.
    local function relog(client, warm, locale)
        local e, n, _, loot = setup({ locale = locale })
        if locale == "koKR" then
            for id, name in pairs({ [14047] = "룬무늬 옷감", [4338] = "마법 옷감", [14344] = "눈부신 큰 결정" }) do
                local item = e.state.items[id]
                item.name, item.link = name, item.link:gsub("%[.-%]", "[" .. name .. "]")
            end
        end
        loot(14047, 4); loot(4338, 3); loot(14344)
        n.Tracker.PauseSession()
        e.FireEvent("PLAYER_LOGOUT")
        for _, face in ipairs(warm(n.Media)) do client.ready[face] = true end
        local e2, n2 = boot({ savedDB = e.HIVEFarmDB, onFontString = client.hook, locale = locale })
        local fired = 0
        local function tick()
            local last = #e2.state.timers
            while fired < last do
                fired = fired + 1
                local t = e2.state.timers[fired]
                if not t.done then t.done = true; t.cb() end
            end
        end
        return e2, n2, find(e2, "lootBlock"), tick
    end

    local function shownNames(tile)
        local out = {}
        for i = 1, 3 do
            local fs = tile.lootRows[i].name
            assert(fs._drawn, "blank name in row " .. i)
            assert(fs:GetWidth() <= #fs:GetText() * 7 + 1, "the count stands right behind the name")
            out[i] = fs:GetText()
        end
        return table.concat(out, ", ")
    end
    local THREE = "Large Brilliant Shard, Runecloth, Mageweave Cloth"

    test("Korean loot waits for Hangul even if a Latin fallback has width, then returns after login", function()
        for _, c in ipairs(CLIENTS) do
            local client = coldClient(c[2], c[3])
            local _, n, tile, tick = relog(client, function() return { GAME } end, "koKR")
            eq(tile.lootBlock:IsShown(), false, c[1])
            local fallback = "Fonts\\K_Pagetext.ttf"
            assert(client.wanted[n.Media.FONT_BODY] and client.wanted[fallback])
            client.ready[fallback] = true
            tick()
            eq(tile.lootBlock:IsShown(), true, c[1])
            eq(tile.lootRows[1].name._font[1], fallback)
            eq(shownNames(tile), "눈부신 큰 결정, 룬무늬 옷감, 마법 옷감")
            client.ready[n.Media.FONT_BODY] = true
            tick()
            eq(tile.lootRows[1].name._font[1], "Fonts\\2002.ttf")
            eq(shownNames(tile), "눈부신 큰 결정, 룬무늬 옷감, 마법 옷감")
        end
    end)

    test("After a login the item names stand in another face until the client has read theirs", function()
        for _, c in ipairs(CLIENTS) do
            local client = coldClient(c[2], c[3])
            local _, n, tile, tick = relog(client, function(m) return { m.FONT_STRONG, m.FONT_LARGE, m.FONT_TITLE, m.FONT_SECTION, GAME } end)
            eq(tile.lootBlock:IsShown(), true, c[1])
            eq(shownNames(tile), THREE, c[1])
            eq(tile.lootRows[1].name._font[1], n.Media.FONT_STRONG, c[1])
            assert(client.wanted[n.Media.FONT_BODY], c[1] .. ": nothing makes the client read the file")
            client.ready[n.Media.FONT_BODY] = true
            tick()
            eq(shownNames(tile), THREE, c[1])
            eq(tile.lootRows[1].name._font[1], n.Media.FONT_BODY, c[1])
        end
    end)

    test("While the client cannot write a single name the loot list is gone, and it comes back by itself", function()
        for _, c in ipairs(CLIENTS) do
            local client = coldClient(c[2], c[3])
            local e, n, tile, tick = relog(client, function() return {} end)
            eq(tile.lootBlock:IsShown(), false, c[1] .. ": no icons and sums without names")
            local without = tile:GetHeight()
            n.Window.Toggle()
            eq(e.HIVEFarmWindow:IsShown(), true, c[1] .. ": the menu opens without a font too")
            n.HUD.Refresh()
            eq(tile.lootBlock:IsShown(), false, c[1])
            tick()
            eq(tile.lootBlock:IsShown(), false, c[1])
            for _, face in ipairs({ "FONT_BODY", "FONT_STRONG", "FONT_LARGE", "FONT_TITLE", "FONT_SECTION" }) do
                assert(client.wanted[n.Media[face]], c[1] .. ": nothing makes the client read " .. face)
                client.ready[n.Media[face]] = true
            end
            client.ready[GAME] = true
            tick()
            eq(tile.lootBlock:IsShown(), true, c[1])
            assert(tile:GetHeight() > without, "the tile makes room for it again")
            eq(shownNames(tile), THREE, c[1])
            eq(tile.lootRows[1].name._font[1], n.Media.FONT_BODY, c[1])
            for _, fs in ipairs(client.texts) do
                -- The unseen text of a face nobody uses may wait
                if fs:GetText() ~= "" and fs:GetAlpha() > 0 then assert(fs._drawn, c[1] .. ": still blank: " .. fs:GetText()) end
            end
            -- Nothing is left to ask for.
            local asked = #e.state.timers
            n.HUD.Refresh()
            eq(#e.state.timers, asked)
        end
    end)

    test("A font that never comes is not asked for without end, and the names stay readable", function()
        for _, c in ipairs(CLIENTS) do
            local client = coldClient(c[2], c[3])
            local e, n, tile, tick = relog(client, function() return { GAME } end)
            eq(shownNames(tile), THREE, c[1])
            for _ = 1, 20 do tick() end
            local asked = #e.state.timers
            for _ = 1, 5 do n.HUD.Refresh(); tick() end
            eq(#e.state.timers, asked, c[1])
            eq(tile.lootBlock:IsShown(), true, c[1])
            eq(shownNames(tile), THREE, c[1])
            eq(tile.lootRows[1].name._font[1], GAME, c[1])
            -- The next loading screen is another chance
            e.FireEvent("PLAYER_ENTERING_WORLD")
            for _, face in ipairs({ "FONT_BODY", "FONT_STRONG", "FONT_LARGE", "FONT_TITLE", "FONT_SECTION" }) do
                client.ready[n.Media[face]] = true
            end
            tick()
            eq(shownNames(tile), THREE, c[1])
            eq(tile.lootRows[1].name._font[1], n.Media.FONT_BODY, c[1])
        end
    end)

    test("A drop the client does not know yet has its name from the chat link, also after a login", function()
        local e, n, tile = setup()
        local link = "|cnIQ3:|Hitem:9477::::::::60:::::::|h[The Chief's Enforcer]|h|r"
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        for _, t in ipairs(e.state.timers) do
            if t.delay == 0 and not t.done then t.done = true; t.cb() end
        end
        eq(tile.lootRows[1].name:GetText(), "The Chief's Enforcer")
        n.Tracker.PauseSession()
        e.FireEvent("PLAYER_LOGOUT")
        -- A session saved by an earlier version
        for _, entry in pairs(e.HIVEFarmDB.session.items) do entry.name = "Item #9477" end
        local e2 = boot({ savedDB = e.HIVEFarmDB })
        eq(find(e2, "lootBlock").lootRows[1].name:GetText(), "The Chief's Enforcer")
    end)
end
