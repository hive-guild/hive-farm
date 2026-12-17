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
