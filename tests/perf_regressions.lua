-- Performance & regression tests for 1.4.1 (incremental bag scans, cache invalidation,
-- 1.4.0 council follow-ups: autoStart+denial, estimate star in New tooltips & /hf status).
return function(test, eq, boot)
    local function findWidget(env, field)
        for i = 1, #env.state.frames do
            local f = env.state.frames[i]
            if f[field] ~= nil then return f end
        end
    end

    test("Autostart reverts an empty session when WoW refuses instance entry after loading", function()
        -- Scenario A1: refusal while still reporting inside instance
        do
            local e, n = boot({ locale = "deDE" })
            n.db.hud.autoStart = true
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            eq(n.db.session.running, true, "A1: autoStart starts fresh session on instance entry")
            e.state.now = e.state.now + 2
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.db.session.running, false, "A1: refusal reverts empty auto-started session back to Ready")
            eq(n.Tracker.GetStats().hasData, false, "A1: reverted session has no stray data")
            eq(n.db.run, nil, "A1: unconfirmed run cleared on refusal")
        end

        -- Scenario A2: bounce directly back into a resting city before refusal message arrives
        do
            local e, n = boot({ locale = "deDE" })
            n.db.hud.autoStart = true
            n.db.hud.autoPauseIdle = true
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            eq(n.db.session.running, true, "A2: autoStart started session")
            e.state.now = e.state.now + 1
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = false, "none", 0, ""
            e.state.resting, e.state.zoneName = true, "Orgrimmar"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            n.Tracker.CheckIdleAutoPause(false, e.state.now)
            eq(n.db.session.autoPauseReason, "resting", "A2: bounce into resting zone auto-paused")
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.db.session.running, false, "A2: refusal reverts bounced session")
            eq(n.db.session.autoPauseReason, nil, "A2: resting auto-pause cleared on revert")
        end

        -- Scenario A3: manually started session is NEVER reverted on refusal
        do
            local e, n = boot({ locale = "deDE" })
            n.db.hud.autoStart = true
            n.Tracker.StartSession()
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.now = e.state.now + 1
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.db.session.running, true, "A3: manual session stays running after instance refusal")
        end

        -- Scenario B: re-entering while entryDeniedUntil is active waits for real activity before autoStart
        do
            local e, n = boot({ locale = "deDE" })
            n.db.hud.autoStart = true
            -- Trigger initial refusal so entryDeniedUntil is set
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.now = e.state.now + 1
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            eq(n.db.session.running, false, "B: first refusal left session Ready")
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = false, "none", 0, ""
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            -- Second entry attempt under active entryDeniedUntil: must NOT autoStart yet
            e.state.now = e.state.now + 5
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            eq(n.db.session.running, false, "B: unconfirmed re-entry under entryDeniedUntil waits for activity")
            -- First real money loot confirms entry and starts session BEFORE recording the loot
            e.FireEvent("CHAT_MSG_MONEY", "Ihr erbeutet 2 Gold, 50 Silber.")
            eq(n.db.session.running, true, "B: real activity confirms entry and triggers autoStart")
            eq(n.Tracker.GetStats().rawCopper, 25000, "B: confirming loot is recorded in the started session")
        end
    end)

    test("A zone event between the refusal and the way out starts nothing", function()
        for _, order in ipairs({ "after", "before" }) do
            local e, n = boot({ locale = "deDE" })
            n.db.hud.autoStart = true
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.now = e.state.now + 1
            if order == "before" then e.FireEvent("ZONE_CHANGED_NEW_AREA") end
            e.FireEvent("UI_ERROR_MESSAGE", 1, e.ERR_TOO_MANY_INSTANCES)
            for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do e.FireEvent(event) end
            eq(n.db.session.running, false, order .. ": still inside, still Ready")
            eq(n.db.run, nil, order .. ": no timer for a refused visit")
            e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = false, "none", 0, ""
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.now = e.state.now + 600
            eq(n.db.session.startedAt, nil, order)
            eq(n.Tracker.GetStats().elapsed, 0, order)
        end
    end)

    test("A secret value is recognised before anything is compared with it", function()
        local e, n = boot()
        e.state.secretChecks = 0
        eq(n.Plain(nil), false)
        eq(e.state.secretChecks, 1, "asked before the nil comparison")
        local hidden = {}
        e.state.secretValues[hidden] = true
        eq(n.Plain(hidden), false)
        eq(n.Plain(false), true)
    end)

    test("A price source that got ready late reaches the next drop once any item has loaded", function()
        local e, n = boot({ locale = "enUS" })
        local function item(id, name)
            local link = "|cffffffff|Hitem:" .. id .. "::::::::60:::::::|h[" .. name .. "]|h|r"
            return link, { id = id, name = name, link = link, quality = 1, sellPrice = 1000, bindType = 0, classID = 7 }
        end
        local ready
        e.TSM_API = {
            ToItemString = function(link) return "i:" .. link:match("item:(%d+)") end,
            GetCustomPriceValue = function() return ready and 20000 or nil end,
        }
        n.Prices.InvalidateCache()
        n.Tracker.StartSession()
        local cloth, clothData = item(50001, "Cloth")
        e.state.items[50001] = clothData
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(cloth))
        eq(n.Tracker.GetStats().ahEstCopper, 0, "no quote yet")
        ready = true
        local other, otherData = item(50002, "Other")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(other))
        e.state.items[50002] = otherData
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 50002, true)
        local before = n.Tracker.GetStats().ahEstCopper
        assert(before > 0, "the loaded item has its quote")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(cloth))
        eq(n.Tracker.GetStats().ahEstCopper, before * 3, "both cloth drops follow the quote")
    end)

    test("Estimate star appears on session value in /hf status and New tooltips, and window New tooltip uses net", function()
        local e, n = boot({ locale = "deDE" })
        local link = "|cff1eff00|Hitem:40200::::::::60:::::::|h[Testklinge]|h|r"
        e.state.items[40200] = { id = 40200, name = "Testklinge", link = link, quality = 2, sellPrice = 10000, bindType = 2, classID = 2, itemLevel = 45 }
        e.Auctionator = { API = { v1 = {
            GetAuctionPriceByItemLink = function() return 100000 end, -- 10g gross -> 9g 50s net (AH est)
        } } }
        n.Prices.InvalidateCache()
        n.db.prices.deductRepairs = true
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        n.db.session.repairCopper = 30000 -- 3g repair -> gross 9g 50s, net 6g 50s
        n.Emit("TRACKER_UPDATED")

        -- /hf status must star both GPH and session total (6g 50s*)
        local chatBefore = #e.state.chat
        n.HandleSlash("status")
        local line = e.state.chat[#e.state.chat] or ""
        assert(#e.state.chat > chatBefore and line:find("6g 50s*", 1, true),
            "/hf status stars estimated session value: " .. tostring(line))

        -- HUD New-button tooltip must star session value
        n.HUD.SetShown(true)
        local compact = findWidget(e, "gphBlock")
        assert(compact and compact.newBtn, "compact HUD newBtn exists")
        compact.newBtn._scripts.OnEnter(compact.newBtn)
        local hudTip = table.concat(e.GameTooltip.lines, "\n")
        assert(hudTip:find("6g 50s*", 1, true), "HUD New tooltip stars net session value: " .. hudTip)

        -- Window Session New-button tooltip must show st.net (6g 50s*) instead of st.gross (9g 50s)
        n.Window.Show("session")
        local sess = findWidget(e, "slotRows")
        assert(sess and sess.newBtn, "window session newBtn exists")
        sess.newBtn._scripts.OnEnter(sess.newBtn)
        local winTip = table.concat(e.GameTooltip.lines, "\n")
        assert(winTip:find("6g 50s*", 1, true), "Window New tooltip shows net value with star: " .. winTip)
        assert(not winTip:find("9g 50s", 1, true), "Window New tooltip does not show gross value: " .. winTip)
    end)

    test("Incremental BAG_UPDATE(bagID) skips clean bags and falls back safely on anomalies", function()
        local e, n = boot({ locale = "enUS", enchanter = true, skipWorld = true })
        local st = e.state
        st.bags[0] = { slots = 20, bagType = 0, items = {} }
        for b = 1, 4 do
            st.bags[b] = { slots = 16, bagType = 0, items = {} }
            for sl = 1, 16 do
                local id = 21000 + b * 100 + sl
                local link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Old %d]|h|r"):format(id, id)
                st.items[id] = { id = id, name = "Old " .. id, link = link, quality = 1, sellPrice = 100, classID = 7 }
                st.bags[b].items[sl] = { itemID = id, stackCount = 1, hyperlink = link, isBound = false }
            end
        end
        e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        n.Tracker.StartSession()
        -- First full baseline snapshot
        e.FireEvent("BAG_UPDATE_DELAYED")

        local reads, origGet = 0, e.C_Container.GetContainerItemInfo
        e.C_Container.GetContainerItemInfo = function(bag, slot)
            reads = reads + 1
            return origGet(bag, slot)
        end

        -- 1. Drop into bag 0 with BAG_UPDATE(0) -> scans ONLY bag 0 (20 slots, not 84!)
        local dropId = 31001
        local dropLink = "|cnIQ2:|Hitem:31001::::::::60:::::::|h[Fresh Green]|h|r"
        st.items[dropId] = { id = dropId, name = "Fresh Green", link = dropLink, quality = 2, itemLevel = 55,
            sellPrice = 5000, bindType = 2, classID = 4 }
        st.bags[0].items[1] = { itemID = dropId, stackCount = 1, hyperlink = dropLink, isBound = false }
        e.Auctionator = { API = { v1 = {
            GetDisenchantPriceByItemLink = function() return 25000 end,
            GetAuctionPriceByItemLink = function() return 3000 end,
        } } }
        n.Prices.InvalidateCache()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(dropLink))
        e.FireEvent("BAG_UPDATE", 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(reads, 20, "incremental BAG_UPDATE(0) reads only the 20 slots of bag 0")
        eq(#n.Disenchant.GetQueue(), 1, "incremental scan still admits the fresh drop to disenchant queue")

        -- 2. Without BAG_UPDATE, BAG_UPDATE_DELAYED falls back to full scan (84 slots)
        reads = 0
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(reads, 84, "BAG_UPDATE_DELAYED without BAG_UPDATE falls back to full 84-slot scan")

        -- 3. Free-slot count change in bag 2 without BAG_UPDATE(2) still forces bag 2 to scan
        reads = 0
        st.bags[2].items[16] = nil
        e.FireEvent("BAG_UPDATE", 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(reads, 36, "silent free-slot drift in bag 2 triggers scan of bag 0 (20) + bag 2 (16)")

        -- 4. BAG_CONTAINER_UPDATE forces full scan on next BAG_UPDATE_DELAYED
        reads = 0
        e.FireEvent("BAG_CONTAINER_UPDATE")
        e.FireEvent("BAG_UPDATE", 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(reads, 84, "BAG_CONTAINER_UPDATE forces full 84-slot scan")

        -- 5. Cross-bag duplicate GUID (same GUID in clean bag 1 and dirty bag 0) is caught as a gap
        local dupGuid = "Item-dup-cross-bag"
        local dupId = 31002
        local dupLink = "|cnIQ2:|Hitem:31002::::::::60:::::::|h[Dup Blade]|h|r"
        st.items[dupId] = { id = dupId, name = "Dup Blade", link = dupLink, quality = 2, itemLevel = 55,
            sellPrice = 5000, bindType = 2, classID = 2 }
        st.bags[1].items[1] = { itemID = dupId, stackCount = 1, hyperlink = dupLink, isBound = false, guid = dupGuid }
        e.FireEvent("BAG_UPDATE_DELAYED") -- baseline knows dupGuid in bag 1
        st.bags[0].items[2] = { itemID = dupId, stackCount = 1, hyperlink = dupLink, isBound = false, guid = dupGuid }
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(dupLink))
        e.FireEvent("BAG_UPDATE", 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        local foundDup = false
        for _, q in ipairs(n.Disenchant.GetQueue()) do
            if q.id == dupId then foundDup = true end
        end
        eq(foundDup, false, "cross-bag duplicate GUID is never admitted during incremental scan")
    end)

    test("Prices EventScope isolates cache per event and Core formatters stay exact", function()
        local e, n = boot({ locale = "deDE" })
        local id = 42001
        local link = "|cffffffff|Hitem:42001::::::::60:::::::|h[Stoff]|h|r"
        e.state.items[id] = { id = id, name = "Stoff", link = link, quality = 1, sellPrice = 200, bindType = 0, classID = 7 }

        n.Prices.BeginEventScope()
        local m1 = n.Prices.GetItemMeta(link, id)
        local m2 = n.Prices.GetItemMeta(link, id)
        assert(m1 == m2, "within EventScope GetItemMeta reuses cached table")
        n.Prices.EndEventScope()

        -- Mutate item between events: outside EventScope GetItemMeta must see the live update!
        e.state.items[id].sellPrice = 999
        local m3 = n.Prices.GetItemMeta(link, id)
        eq(m3.sellPrice, 999, "after EndEventScope GetItemMeta reads live data again")

        -- Core formatting parity across cache boundaries
        eq(n.FormatGold(0, true), "0g")
        eq(n.FormatGold(0, false), "0c")
        eq(n.FormatGold(125050, false), "12g 50s")
        eq(n.FormatGold(123456789, false), "12.345g")
        eq(n.FormatGPH(123456789), "12.346g")
        eq(n.FormatCoins(123456789), "12.345g 67s 89c")
        eq(n.FormatDuration(3661, false), "01:01:01")
        eq(n.FormatDuration(65, false), "01:05")
        eq(n.FormatDurationShort(3661), "1:01:01")
        eq(n.Upper("Händler-Übersicht öäü"), "HÄNDLER-ÜBERSICHT ÖÄÜ")
    end)

    test("HUD mode switches keep compact GPH text and color fresh, and EQUIPMENT_SETS_CHANGED invalidates DE fast-path", function()
        -- 1. Micro -> Compact mode switch must never show stale or empty GPH text/color
        do
            local e, n = boot({ locale = "deDE" })
            n.HUD.SetShown(true)
            n.HUD.SetMode("micro")
            n.Tracker.StartSession()
            e.FireEvent("CHAT_MSG_MONEY", "Ihr erbeutet 12 Gold.")
            e.state.now = e.state.now + 60
            e.state.tickers[1].cb()
            local micro = findWidget(e, "dotSep")
            local compact = findWidget(e, "gphBlock")
            eq(micro.gph:GetText(), "720g", "micro shows live 720g/h")
            n.HUD.SetMode("compact")
            eq(compact.gph:GetText(), "720g", "switching micro -> compact updates compact GPH text immediately")
            eq(compact.gph._textColor[1], n.UI.COLOR.gold[1], "switching micro -> compact updates compact GPH color")
            -- Switch back to micro, change rate, then back to compact
            n.HUD.SetMode("micro")
            e.FireEvent("CHAT_MSG_MONEY", "Ihr erbeutet 12 Gold.")
            e.state.tickers[1].cb()
            eq(micro.gph:GetText(), "1.440g", "micro shows updated 1.440g/h")
            n.HUD.SetMode("compact")
            eq(compact.gph:GetText(), "1.440g", "compact updates after micro rate change")
        end

        -- 2. Saving a fresh drop into a Blizzard equipment set invalidates DE.Scan(false) fast-path
        do
            local e, n = boot({ locale = "enUS", enchanter = true, skipWorld = true })
            local st = e.state
            st.bags[0] = { slots = 20, bagType = 0, items = {} }
            e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
            n.Tracker.StartSession()
            e.FireEvent("BAG_UPDATE_DELAYED")
            local id = 31555
            local link = "|cnIQ2:|Hitem:31555::::::::60:::::::|h[Set Ring]|h|r"
            st.items[id] = { id = id, name = "Set Ring", link = link, quality = 2, itemLevel = 55,
                sellPrice = 4000, bindType = 2, classID = 4 }
            st.bags[0].items[1] = { itemID = id, stackCount = 1, hyperlink = link, isBound = false }
            e.Auctionator = { API = { v1 = {
                GetDisenchantPriceByItemLink = function() return 25000 end,
                GetAuctionPriceByItemLink = function() return 3000 end,
            } } }
            n.Prices.InvalidateCache()
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
            e.FireEvent("BAG_UPDATE", 0)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(#n.Disenchant.GetQueue(), 1, "fresh ring enters DE queue")
            -- Protect the item via Blizzard Equipment Manager and fire EQUIPMENT_SETS_CHANGED, then combat BAG_UPDATE_DELAYED
            e.C_Container.GetContainerItemEquipmentSetInfo = function(bag, slot)
                if bag == 0 and slot == 1 then return true, "Tank" end
                return false
            end
            e.FireEvent("EQUIPMENT_SETS_CHANGED")
            st.combat = true
            e.FireEvent("BAG_UPDATE_DELAYED")
            st.combat = false
            eq(#n.Disenchant.GetQueue(), 0, "EQUIPMENT_SETS_CHANGED invalidates DE.Scan(false) fast-path and drops protected gear")
        end
    end)
end
