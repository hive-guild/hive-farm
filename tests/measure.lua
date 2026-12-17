-- Run with lua5.1 tests/measure.lua [path/to/HIVEFarm]. No game client required.
-- Compare versions with the same stub. This measures allocations per tick,
-- including stub UI calls, not retained memory or in-game frame time.
local stub = dofile("tests/wowstub.lua")
local env, ns = stub.LoadAddon(arg[1] or "HIVEFarm", { locale = "deDE" })
env.FireEvent("ADDON_LOADED", "HIVEFarm")
env.FireEvent("PLAYER_LOGIN")
env.FireEvent("PLAYER_ENTERING_WORLD")
local state = env.state
print(ns.VERSION, "login frames", #state.frames)
ns.Tour.Dismiss(true)
assert(#state.tickers == 1)
local callback = state.tickers[1].cb

local function tick()
    state.now = state.now + 1
    callback()
end

local function measure(view, count)
    for _ = 1, 3 do tick() end
    collectgarbage("collect")
    collectgarbage("stop")
    local start = collectgarbage("count")
    for _ = 1, count do tick() end
    local allocated = collectgarbage("count") - start
    collectgarbage("restart")
    print(("%-8s %7.3f KiB/tick  (%d ticks)"):format(view, allocated / count, count))
end

measure("Idle", 600)
ns.Tracker.StartSession()
for i = 1, 80 do
    local name, id = "Testbeute " .. i, 30000 + i
    local link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[%s]|h|r"):format(id, name)
    state.items[id] = { name = name, link = link, quality = 1, icon = 132892,
        sellPrice = 100 + 11 * i, bindType = 0, classID = 7 }
    env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(link))
end
assert(ns.db.session.running and ns.db.hud.shown and #ns.Tracker.GetSortedItems() == 80)
measure("HUD", 120)
for _, tab in ipairs({ "session", "stats", "prices" }) do
    ns.Window.Show(tab)
    if tab == "session" then print("session frames", #state.frames) end
    measure(tab, 120)
end

-- Also exercise a complete loot burst in both event orders. A slot read
-- means one call to GetContainerItemInfo, not a frame-time estimate.
-- The 64 old items, 10 new drops and resulting disenchant queue are the same
-- for both versions. Include all short retries in the measurement.
local function burst(bagsFirst)
    local e, n = stub.LoadAddon(arg[1] or "HIVEFarm", { locale = "enUS", enchanter = true })
    local st = e.state
    e.FireEvent("ADDON_LOADED", "HIVEFarm")
    e.FireEvent("PLAYER_LOGIN")
    e.Auctionator = { API = { v1 = {
        GetDisenchantPriceByItemLink = function() return 25000 end,
        GetAuctionPriceByItemLink = function() return 3000 end,
    } } }
    st.bags[0] = { slots = 20, bagType = 0, items = {} }
    for i = 1, 4 do
        local bag = { slots = 16, bagType = 0, items = {} }
        st.bags[i] = bag
        for slot = 1, 16 do
            local id = 20000 + i * 100 + slot
            local link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Old]|h|r"):format(id)
            st.items[id] = { id = id, name = "Old", link = link, quality = 1, sellPrice = 225, classID = 7 }
            bag.items[slot] = { itemID = id, stackCount = 1, hyperlink = link, isBound = false }
        end
    end
    st.inInstance, st.instanceType, st.instanceID, st.instanceName = true, "party", 209, "Zul'Farrak"
    e.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    n.Tour.Dismiss(true)
    n.Tracker.StartSession()
    local first = #st.timers + 1
    local reads, get = 0, e.C_Container.GetContainerItemInfo
    e.C_Container.GetContainerItemInfo = function(...)
        reads = reads + 1
        return get(...)
    end
    local items = st.bags[0].items
    for i = 1, 10 do
        local id = 30000 + i
        local quality = i == 1 and 3 or (i <= 3 and 2 or (i <= 7 and 1 or 0))
        local link = ("|cnIQ%d:|Hitem:%d::::::::60:::::::|h[Drop %d]|h|r"):format(quality, id, i)
        st.items[id] = { id = id, name = "Drop " .. i, link = link, quality = quality, itemLevel = 60,
            icon = 132535, sellPrice = i <= 3 and 8000 or 100, bindType = i == 1 and 1 or (i <= 3 and 2 or 0),
            classID = i <= 3 and 4 or (i <= 5 and 7 or (i <= 7 and 0 or 15)) }
        items[i] = { itemID = id, stackCount = 1, hyperlink = link, isBound = i == 1 }
    end
    if bagsFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
    for i = 1, 10 do e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(items[i].hyperlink)) end
    if not bagsFirst then e.FireEvent("BAG_UPDATE_DELAYED") end
    local i = first
    while i <= #st.timers do
        assert(i - first < 200, "unexpected retry loop")
        local timer = st.timers[i]
        if timer.delay <= 1 then timer.cb() end
        i = i + 1
    end
    -- Faster scans only count if they still find the very same items.
    local drops, queue = n.Tracker.GetSortedItems(), n.Disenchant.GetQueue()
    assert(#drops == 10 and #queue == 3, "different loot or queue")
    local got, offered = {}, {}
    for _, entry in ipairs(drops) do got[entry.id] = entry.count end
    for _, entry in ipairs(queue) do offered[entry.id] = entry.slot end
    for slot = 1, 10 do
        local id = 30000 + slot
        assert(got[id] == 1, "wrong loot in the comparison")
        assert(offered[id] == (slot <= 3 and slot or nil), "wrong disenchant candidate")
    end
    print(("10 drops, %s first: %d slot reads (%d slots, 64 old items)"):format(
        bagsFirst and "bags" or "chat", reads, 84))
end

burst(false)
burst(true)
