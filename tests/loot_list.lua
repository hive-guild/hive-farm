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
        local function loot(id, qty, later)
            e.state.now = e.state.now + (later or 0)
            local link = e.state.items[id].link
            e.FireEvent("CHAT_MSG_LOOT", qty and qty > 1 and e.LOOT_ITEM_SELF_MULTIPLE:format(link, qty)
                or e.LOOT_ITEM_SELF:format(link))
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
            assert(tile.lootSortBtn.ico._texture:find("sort-value", 1, true))
            eq(names(), "Large Brilliant Shard, Runecloth, Mageweave Cloth")
            tile.lootSortBtn:Click()
            eq(n.db.hud.lootSort, "latest")
            assert(tile.lootSortBtn.ico._texture:find("sort-latest", 1, true))
            eq(e.GameTooltip.lines[1], L.LOOT_BY_LATEST, "the tooltip names the order")
            eq(names(), "Silk Cloth, Mageweave Cloth, Runecloth", "same second: the later drop leads")
            assert(table.concat(e.GameTooltip.lines, "\n"):find(L.LOOT_SORT_TO_VALUE, 1, true))
            loot(14344, 1, 5)
            eq(names(), "Large Brilliant Shard, Silk Cloth, Mageweave Cloth", "an item moves up when it drops again")
            n.Window.Show("hud")
            local page = find(e, "sortSeg")
            page.sortSeg.buttons[1]:Click()
            eq(n.db.hud.lootSort, "value")
            eq(names(), "Large Brilliant Shard, Runecloth, Mageweave Cloth")
            page.partToggles[3]:Click()
            eq(n.db.hud.showLootTicker, false)
            eq(page.sortSeg._disabled, true, "no order without a list")
            eq(tile.lootBlock:IsShown(), false)
        end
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
        eq(tile.lootRows[1].add:GetText(), "+2", "drops within the moment add up")
        eq(tile.lootRows[1].glow:IsShown(), true)
        loot(4338, 3)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Mageweave Cloth")
        eq(tile.lootRows[3].add:GetText(), "+3")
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
        eq(e.HIVEFarmLootTip.name:GetText(), "Silk Cloth")
        eq(last.add:IsShown(), false)
        last._mouseOver = false
        last._scripts.OnLeave(last)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Broken Fang", "the drop that had to wait gets its moment")
        settle()
        eq(names(), quiet)
        -- Click-through in combat: the mouse no longer counts
        last._mouseOver = true
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        loot(4306)
        eq(names(), borrowed)
        e.state.combat = false
        last._mouseOver = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        settle()
        -- A late timer never adds an old drop to a new one
        loot(4338, 1)
        loot(4338, 2, 30)
        eq(tile.lootRows[3].add:GetText(), "+2")
        settle()
        -- A new session forgets the highlight
        loot(4338, 1)
        n.Tracker.ResetSession(false)
        n.Tracker.StartSession()
        loot(4338, 2)
        eq(names(), "Mageweave Cloth")
        eq(tile.lootRows[1].add:GetText(), "+2")
        settle()
        -- No timers for a list nobody sees
        n.HUD.SetMode("micro")
        local timers = #e.state.timers
        loot(4338, 1)
        for i = timers + 1, #e.state.timers do assert(e.state.timers[i].delay ~= 5, "no highlight timer in the micro bar") end
        n.HUD.SetMode("compact")
        eq(tile.lootRows[1].add:IsShown(), false)
    end)

    test("A cheap drop never pushes a better fresh one out of the last row", function()
        local _, _, tile, loot, names, settle = setup()
        loot(14344, 2); loot(12364); loot(14047, 9)
        settle()
        loot(14047, 4); loot(4306)
        eq(names(), "Large Brilliant Shard, Huge Emerald, Runecloth")
        eq(tile.lootRows[3].add:GetText(), "+4")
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
        eq(last.add:GetText(), "+2", "both drops from the meantime")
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
        n.Window.Show("hud")
        local seg = find(e, "sortSeg").sortSeg
        seg.buttons[1]:Click()
        eq(names(), "Item1, Item2, Item3")
        tile.lootBlock._scripts.OnMouseWheel(tile.lootBlock, -1)
        eq(tile.lootExpandBtn.lbl:GetText(), n.L.LOOT_MORE_N:format(7) .. " · " .. n.FormatGold(55000 - 9000 - 8000 - 7000, true),
            "the value stays while scrolling")
        seg.buttons[2]:Click()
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

    test("The loot tooltip shows icon, total, price each and source, and follows new drops", function()
        for _, locale in ipairs({ "enUS", "deDE" }) do
            local e, n, tile, loot = setup({ locale = locale })
            local L, row = n.L, tile.lootRows
            loot(14047, 4)
            row[1]._scripts.OnEnter(row[1])
            local tip = e.HIVEFarmLootTip
            local function line(label)
                for _, r in ipairs(tip.rows) do if r.l:IsShown() and r.l:GetText() == label then return r.r:GetText() end end
            end
            eq(tip:IsShown(), true)
            eq(tip.icon._texture, e.state.items[14047].icon)
            eq(tip.name:GetText(), "Runecloth")
            eq(tip.sub:GetText(), L.TIP_LOOT_COUNT:format(4) .. " · " .. L.TIP_LOOT_NOW)
            eq(tip.valueLbl:GetText(), L.TIP_LOOT_TOTAL)
            eq(tip.value:GetText(), n.FormatCoins(4000))
            eq(line(L.TIP_LOOT_EACH), "4 × " .. n.FormatCoins(1000), "the total explains itself")
            eq(line(L.TIP_LOOT_PRICE), L.SRC_CHIP_VND)
            eq(e.GameTooltip:IsOwned(row[1]), false)
            loot(14047, 1, 130)
            eq(tip.value:GetText(), n.FormatCoins(5000), "an open tooltip follows the drop")
            e.state.now = e.state.now + 120
            n.LootTip.Refresh()
            eq(tip.sub:GetText(), L.TIP_LOOT_COUNT:format(5) .. " · " .. L.TIP_LOOT_MINUTES:format(2))
            assert(n.Tracker.SetItemRule("item:14047:0", 14047, "custom", 500, false, e.state.items[14047].link))
            eq(line(L.TIP_LOOT_PRICE), L.RULE_MODE_CUSTOM)
            eq(line(L.TIP_LOOT_EACH), "5 × " .. n.FormatCoins(500))
            row[1]._scripts.OnLeave(row[1])
            eq(tip:IsShown(), false)
            eq(tip._events.MODIFIER_STATE_CHANGED, nil, "no events while hidden")
            -- A single item needs no sum
            loot(12364)
            row[1]._scripts.OnEnter(row[1])
            eq(tip.name:GetText(), "Huge Emerald")
            eq(tip.valueLbl:GetText(), L.TIP_LOOT_VALUE)
            eq(line(L.TIP_LOOT_EACH), nil)
            -- Hiding the HUD closes it, also without a leave event
            n.HUD.SetShown(false)
            eq(tip:IsShown(), false)
        end
    end)

    test("An unknown price stays open in the loot list and in its tooltip instead of showing 0g", function()
        local e, n, tile, loot = setup()
        e.state.items[5555] = nil
        loot(14047, 2)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format("|cffffffff|Hitem:5555::::::::60:::::::|h[Unknown]|h|r"))
        local row
        for _, r in ipairs(tile.lootRows) do if r:IsShown() and r._item.id == 5555 then row = r end end
        assert(row, "listed")
        eq(row.val:GetText(), "–")
        row._scripts.OnEnter(row)
        eq(e.HIVEFarmLootTip.value:GetText(), "–")
        eq(e.HIVEFarmLootTip.rows[1].r:GetText(), n.L.PRICE_PENDING)
    end)

    test("The right-click menu replaces the loot tooltip", function()
        local e, _, tile, loot = setup()
        loot(14047, 2)
        local row = tile.lootRows[1]
        row._mouseOver = true
        row._scripts.OnEnter(row)
        eq(e.HIVEFarmLootTip:IsShown(), true)
        row._scripts.OnMouseDown(row, "RightButton")
        row._scripts.OnMouseUp(row, "RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), true)
        eq(e.HIVEFarmLootTip:IsShown(), false)
    end)
end
