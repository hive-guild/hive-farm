-- run.lua: comprehensive Lua 5.1 test suite for HIVE Farm (WoW Forever 16001).
local addonDir = arg[1] or "HIVEFarm"
local stub = dofile("tests/wowstub.lua")

local passed, failed = 0, 0

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write("FAIL [" .. name .. "]: " .. tostring(err) .. "\n")
    end
end

local function eq(actual, expected, msg)
    if actual ~= expected then
        error((msg or "mismatch") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function boot(opts)
    local env, ns = stub.LoadAddon(addonDir, opts)
    env.FireEvent("ADDON_LOADED", "HIVEFarm")
    env.FireEvent("PLAYER_LOGIN")
    if not (opts and opts.skipWorld) then
        env.FireEvent("PLAYER_ENTERING_WORLD")
    end
    return env, ns
end

-- 1. Load-time silence & clean defaults
test("load-time silence and defaults", function()
    local env, ns = stub.LoadAddon(addonDir)
    -- Only the single Core event driver frame may exist before LOGIN
    eq(#env.state.frames, 1, "only boot driver at load time")
    env.FireEvent("ADDON_LOADED", "HIVEFarm")
    env.FireEvent("PLAYER_LOGIN")
    eq(ns.db.hud.mode, "compact", "compact tile is default HUD")
    eq(ns.db.prices.priority[1], "tsm", "TSM first in default priority")
    eq(ns.db.prices.priority[2], "auctionator", "Auctionator second")
    eq(ns.db.prices.enabled.vendor, true, "vendor always enabled")
end)

-- 2. Price source cascade, AH cut, BoP protection, error isolation, stale detection
test("price priority cascade and BoP / AH cut protection", function()
    local env, ns = boot()
    local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
    local bopLink = "|cff0070dd|Hitem:18377::::::::60:::::::|h[Quickstrike Blade]|h|r"
    local grayLink = "|cff9d9d9d|Hitem:9999::::::::60:::::::|h[Broken Fang]|h|r"

    env.state.items[12811] = { name = "Righteous Orb", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0 }
    env.state.items[18377] = { name = "Quickstrike Blade", link = bopLink, quality = 3, icon = 135300, sellPrice = 40000, bindType = 1 }
    env.state.items[9999]  = { name = "Broken Fang", link = grayLink, quality = 0, icon = 134100, sellPrice = 5000, bindType = 0 }

    -- Mock TSM + Auctionator
    local atrCallback
    env.TSM_API = {
        ToItemString = function() return "i:12811" end,
        IsCustomPriceValid = function() return true end,
        GetCustomPriceValue = function(src, itemStr)
            if src == "DBMinBuyout" and itemStr == "i:12811" then return 300000 end -- 30g
            if src == "DBRegionSaleRate" then return 65 end
            return nil
        end,
    }
    env.Auctionator = {
        API = {
            v1 = {
                RegisterForDBUpdate = function(_, cb) atrCallback = cb end,
                GetAuctionPriceByItemLink = function(_, link)
                    if link == orbLink then return 280000 end -- 28g
                    if link == bopLink then return 9999999 end -- must NEVER be used for BoP!
                    if link == grayLink then return 999999 end -- must NEVER be used for Poor!
                    return nil
                end,
                GetDisenchantPriceByItemLink = function(_, link)
                    if link == bopLink then return 65000 end -- 6g 50s DE > 4g vendor
                    return nil
                end,
                GetAuctionAgeByItemLink = function() return 3 end, -- 3 days = stale!
            },
        },
    }
    ns.Prices.OnAddonLoaded("Auctionator")

    -- TSM wins first, with 5% AH cut: 300000 * 0.95 = 285000
    local v, src, isAH, stale = ns.Prices.Evaluate(orbLink, 12811)
    eq(src, "TSM", "TSM wins when first")
    eq(v, 285000, "5% AH cut applied")
    eq(isAH, true, "marked as AH price")
    eq(stale, false, "TSM not flagged stale")

    -- Move Auctionator above TSM -> Auctionator wins (280000 * 0.95 = 266000) + stale = true
    ns.Prices.MovePriority(2, -1)
    local _
    v, src, _, stale = ns.Prices.Evaluate(orbLink, 12811)
    eq(src, "ATR", "Auctionator wins after moving to #1")
    eq(v, 266000, "Auctionator price with 5% cut")
    eq(stale, true, "3-day scan flagged stale")

    -- BoP item NEVER gets AH price, uses Disenchant (65000 > 40000 vendor)
    local bv, bsrc, bAH = ns.Prices.Evaluate(bopLink, 18377)
    eq(bsrc, "ATR-DE", "BoP uses disenchant over vendor")
    eq(bv, 65000, "BoP DE value")
    eq(bAH, false, "BoP never marked AH")

    -- Gray item ALWAYS uses vendor
    local gv, gsrc = ns.Prices.Evaluate(grayLink, 9999)
    eq(gsrc, "VND", "gray trash uses vendor")
    eq(gv, 5000, "gray vendor price")

    -- Broken external addon is pcall-isolated and falls through cleanly
    env.Auctionator.API.v1.GetAuctionPriceByItemLink = function() error("boom") end
    ns.Prices.InvalidateCache()
    local fv, fsrc = ns.Prices.Evaluate(orbLink, 12811)
    eq(fsrc, "TSM", "pcall fallback to TSM when Auctionator errors")
    eq(fv, 285000, "TSM fallback value")

    -- Auctionator DB update callback triggers cache refresh
    assert(type(atrCallback) == "function", "RegisterForDBUpdate wired")
    atrCallback()
end)

-- 3. Inventory delta, money noise filter, repairs, vendor override, remove item
test("bag delta, gold noise filter, repairs and item overrides", function()
    local env, ns = boot({ money = 500000 })
    local shardLink = "|cff0070dd|Hitem:14344::::::::60:::::::|h[Large Brilliant Shard]|h|r"
    env.state.items[14344] = { name = "Large Brilliant Shard", link = shardLink, quality = 3, icon = 132886, sellPrice = 10000, bindType = 0 }
    env.Auctionator = {
        API = { v1 = { GetAuctionPriceByItemLink = function() return 40000 end } },
    }
    ns.db.prices.deductAHCut = false

    env.state.bags[0] = { slots = 16, items = {} }
    ns.Tracker.RefreshBagSnapshot()
    eq(ns.Tracker.GetFreeBagSlots(), 16, "16 free bag slots initially")

    -- Loot 2 shards + 20g raw gold while farming
    env.state.now = env.state.now + 1800 -- 30 min
    env.state.bags[0].items[1] = { itemID = 14344, stackCount = 2, hyperlink = shardLink }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.state.money = env.state.money + 200000
    env.FireEvent("PLAYER_MONEY")

    local st = ns.Tracker.GetStats()
    eq(st.rawCopper, 200000, "20g raw gold")
    eq(st.itemCopper, 80000, "2 x 4g = 8g items")
    eq(st.gross, 280000, "28g gross")
    eq(st.gph, 560000, "56g/h after 30 min")
    eq(st.freeBagSlots, 15, "15 free slots left")

    -- Mail gold MUST NOT inflate raw gold (including delayed bag update inside 1s grace window)
    env.FireEvent("MAIL_SHOW")
    env.state.money = env.state.money + 900000
    env.FireEvent("PLAYER_MONEY")
    env.FireEvent("MAIL_CLOSED")
    env.state.bags[0].items[2] = { itemID = 14344, stackCount = 5, hyperlink = shardLink }
    env.FireEvent("BAG_UPDATE_DELAYED") -- within 1s post-mail grace -> ignored!
    eq(ns.Tracker.GetStats().rawCopper, 200000, "mail gold ignored")
    eq(ns.Tracker.GetStats().itemCopper, 80000, "post-mail grace bag update ignored")

    -- Merchant repair tracked cleanly via money delta; merchant sale does NOT double-count
    env.state.now = env.state.now + 2
    env.state.repairCost = 30000
    env.FireEvent("MERCHANT_SHOW")
    env.RepairAllItems(false)
    env.FireEvent("PLAYER_MONEY")
    env.state.money = env.state.money + 10000 -- selling a gray item
    env.FireEvent("PLAYER_MONEY")
    env.FireEvent("MERCHANT_CLOSED")
    st = ns.Tracker.GetStats()
    eq(st.repairCopper, 30000, "3g repair deducted")
    eq(st.net, 250000, "25g net after repair")
    eq(st.rawCopper, 200000, "vendor sale did not double-count raw gold")

    -- Force vendor override on shard -> drops from 40000 to 10000 each AND survives re-drop!
    ns.Tracker.ForceVendorItem(shardLink)
    eq(ns.Tracker.GetStats().itemCopper, 20000, "forced vendor value applied")
    ns.Tracker.AddLootedItem(shardLink, 14344, 1)
    eq(ns.Tracker.GetStats().itemCopper, 30000, "forced vendor survives re-drop")

    -- Remove item completely
    ns.Tracker.RemoveItem(shardLink)
    eq(ns.Tracker.GetStats().itemCopper, 0, "item removed cleanly")
end)

-- 4. Silent session persistence across logout/login + pause & auto-resume
test("silent logout/login persistence and pause auto-resume", function()
    local env, ns = boot({ now = 1700000000, money = 100000 })
    env.state.now = 1700000300 -- 5 min active
    env.state.money = 150000   -- +5g raw gold
    env.FireEvent("PLAYER_MONEY")

    -- Pause for 60s -> elapsed must NOT advance
    ns.Tracker.TogglePause()
    eq(ns.Tracker.GetStats().paused, true, "paused")
    env.state.now = 1700000360
    eq(ns.Tracker.GetElapsed(), 300, "paused time not counted")

    -- Looting raw gold auto-resumes!
    env.state.money = 160000 -- +1g
    env.FireEvent("PLAYER_MONEY")
    eq(ns.Tracker.GetStats().paused, false, "auto-resumed on gold loot")

    env.state.now = 1700000420 -- +60s more -> total 360s active
    eq(ns.Tracker.GetElapsed(), 360, "active time 360s before logout")

    -- Logout, stay offline 120s (e.g. group reset / alt switch), log back in on fresh addon load
    env.FireEvent("PLAYER_LOGOUT")
    local persistedDB = env.HIVEFarmDB

    local env2, ns2 = boot({ now = 1700000540, savedDB = persistedDB, charName = "Resetpal" })
    eq(ns2.Tracker.GetElapsed(), 360, "elapsed preserved silently across logout/char-switch")
    eq(ns2.Tracker.GetStats().rawCopper, 60000, "gold preserved")
    env2.state.now = 1700000600 -- +60s more -> 420s
    eq(ns2.Tracker.GetElapsed(), 420, "timer continues smoothly after relog")
end)

-- 5. Async uncached item load revalues cleanly
test("async item metadata load revalues item", function()
    local env, ns = boot()
    local link = "|cffa335ee|Hitem:14551::::::::60:::::::|h[Edgemaster's Handguards]|h|r"
    env.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10000000 end } } }
    ns.db.prices.deductAHCut = false

    -- Item not cached yet
    ns.Tracker.AddLootedItem(link, 14551, 1)
    assert(env.state.requestedLoads[14551], "requested item data load")

    -- Client delivers item data
    env.state.items[14551] = { name = "Edgemaster's Handguards", link = link, quality = 4, icon = 132950, sellPrice = 20000, bindType = 0 }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 14551, true)
    local items = ns.Tracker.GetSortedItems()
    eq(items[1].name, "Edgemaster's Handguards", "name updated on async load")
    eq(items[1].quality, 4, "epic quality updated")
    eq(items[1].totalValue, 10000000, "price updated")
end)

-- 6. 5/h Forever instance lockouts & ResetInstances guards
test("5/h Forever lockouts, rolling window and reset guards", function()
    local env, ns = boot({ now = 1700000000 })

    -- Enter Dire Maul, no combat yet -> 0 slots burned
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 429
    env.state.instanceName = "Dire Maul"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    local _, count = ns.Lockouts.GetSlots()
    eq(count, 0, "entering without activity burns 0 slots")

    -- Combat starts -> burns 1 slot
    env.FireEvent("PLAYER_REGEN_DISABLED")
    _, count = ns.Lockouts.GetSlots()
    eq(count, 1, "activity burns 1 slot")

    -- Reset blocked while inside instance
    local okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "cannot reset inside")
    eq(reason, "inside", "inside reason")

    -- Step outside -> reset succeeds
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    local okCall = ns.Lockouts.TriggerReset(false)
    eq(okCall, true, "reset succeeds outside")
    eq(env.state.resetCalls, 1, "ResetInstances called once")

    -- Combat blocks reset
    env.state.combat = true
    okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "combat blocks reset")
    eq(reason, "combat", "combat reason")
    env.state.combat = false

    -- Non-leader in group blocks reset
    env.state.inGroup = true
    env.state.isLeader = false
    okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "non-leader blocked")
    eq(reason, "leader", "leader reason")
    env.state.inGroup = false
    env.state.isLeader = true

    -- Fill to 5/5 cap (advancing clock realistically per run)
    for _ = 2, 5 do
        env.state.now = env.state.now + 60
        ns.Lockouts.RecordSlot("Dire Maul", 429, env.state.now)
    end
    local _, c5, free5 = ns.Lockouts.GetSlots()
    eq(c5, 5, "5/5 used")
    eq(free5, 0, "0 free")
    okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "5/5 blocks normal reset")
    eq(reason, "capped", "capped reason")
    -- Shift override allowed
    local okShift = ns.Lockouts.CanReset(true)
    eq(okShift, true, "shift override allowed")

    -- After 3601s, first slot expires -> 4/5 used, 1 free!
    env.state.now = 1700003601
    local _, c4, free1 = ns.Lockouts.GetSlots()
    eq(c4, 4, "oldest slot pruned after 1 hour")
    eq(free1, 1, "1 free slot")
end)

-- 7. Instance Run Timer & Personal Best (PB), including group logout-reset
test("instance run timer, personal best comparison and group logout-reset", function()
    local env, ns = boot({ now = 1700000000 })

    -- Run 1: 480s in Dire Maul
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 429
    env.state.instanceName = "Dire Maul"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.state.now = 1700000480
    local r1 = ns.Tracker.GetRunState()
    eq(r1.active, true, "run active")
    eq(r1.elapsed, 480, "run elapsed 480s")
    eq(r1.pace, "first", "first run has no PB yet")

    -- Exit instance -> records 480s PB
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    local bests = ns.Tracker.GetBestRuns()
    eq(#bests, 1, "1 instance PB saved")
    eq(bests[1].bestSec, 480, "PB is 480s")

    -- Reset and start Run 2: faster (420s), ends via group logout-reset!
    ns.Lockouts.TriggerReset(false)
    env.state.now = 1700000500
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("LOOT_OPENED")
    env.state.now = 1700000920 -- 420s elapsed -> ahead of 480s PB!
    local r2 = ns.Tracker.GetRunState()
    eq(r2.pace, "ahead", "ahead of PB")
    eq(r2.delta, -60, "60s faster than PB")

    -- Player logs out inside dungeon so teammate resets; logs back in outside 30s later
    env.Logout()
    env.FireEvent("PLAYER_LOGOUT")
    local savedDB = env.HIVEFarmDB

    local _, ns2 = boot({ now = 1700000950, savedDB = savedDB })
    local bests2 = ns2.Tracker.GetBestRuns()
    eq(bests2[1].bestSec, 420, "new PB 420s recorded cleanly without offline time")
    eq(bests2[1].count, 2, "2 runs completed")

    -- Tiny 10s accidental step-in does NOT overwrite PB
    ns2.Tracker.StartRun(429, "Dire Maul", 1700001000)
    ns2.Tracker.MarkRunActivity()
    ns2.Tracker.FinishRun(1700001010)
    eq(ns2.Tracker.GetBestRuns()[1].bestSec, 420, "10s run ignored for PB")

    ns2.Tracker.ClearBestRun(bests2[1].key)
    eq(#ns2.Tracker.GetBestRuns(), 0, "PB cleared")
end)

-- 8. HUD swap button, combat click-through, window tabs and minimap
test("HUD swap, combat click-through, window and minimap", function()
    local env, ns = boot()
    eq(ns.db.hud.mode, "compact", "starts compact")
    ns.HUD.SwapMode()
    eq(ns.db.hud.mode, "micro", "swapped to micro")
    ns.HUD.SwapMode()
    eq(ns.db.hud.mode, "compact", "swapped back to compact")

    -- Combat click-through
    env.FireEvent("PLAYER_REGEN_DISABLED")
    eq(env.HIVEFarmHUD:IsMouseEnabled(), false, "HUD click-through in combat")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(env.HIVEFarmHUD:IsMouseEnabled(), true, "HUD clickable again out of combat")

    -- Frameless + scale + loot ticker live refresh
    ns.db.hud.frameless = true
    ns.db.hud.scale = 0.85
    ns.db.hud.showLootTicker = true
    ns.HUD.Refresh()

    -- Window & all 3 tabs
    ns.Window.Toggle()
    eq(env.HIVEFarmWindow:IsShown(), true, "window opens")
    ns.Window.SelectTab("prices")
    ns.Window.SelectTab("hud")
    ns.Window.SelectTab("session")
    ns.Window.Toggle()
    eq(env.HIVEFarmWindow:IsShown(), false, "window closes")

    -- Slash commands & AddonCompartment
    ns.HandleSlash("swap")
    eq(ns.db.hud.mode, "micro", "slash swap works")
    env.HIVEFarm_OnAddonCompartmentClick(nil, "RightButton")
    eq(env.HIVEFarmWindow:IsShown(), true, "compartment right-click opens window")

    -- Review regressions: Window & HUD mouse dragging + sliders clickable
    eq(env.HIVEFarmWindow:IsMouseEnabled(), true, "main window accepts mouse/drag")
    eq(env.HIVEFarmHUD:IsMouseEnabled(), true, "HUD root accepts mouse/drag")
    local sliderCount = 0
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f._kind == "Slider" then
            sliderCount = sliderCount + 1
            eq(f:IsMouseEnabled(), true, "slider has EnableMouse(true)")
        end
    end
    assert(sliderCount >= 2, "HUD scale and opacity sliders exist")
    eq(ns.Upper("Items zählen ab Qualität"), "ITEMS ZÄHLEN AB QUALITÄT", "German umlaut upper")
end)

-- 9. Review regressions: login bag flood, specialty bags, /reload mid-run, corpse-run
test("regressions: login bag baseline, specialty bags, reload mid-run and corpse-run", function()
    -- A) Login bag flood must NOT log existing inventory as loot; quiver excluded from free slots
    local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
    local env, ns = boot({ now = 1700000000, skipWorld = true })
    env.state.items[12811] = { name = "Righteous Orb", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0 }
    env.state.bags[0] = { slots = 16, bagType = 0, items = { [1] = { itemID = 12811, stackCount = 5, hyperlink = orbLink } } }
    env.state.bags[1] = { slots = 18, bagType = 1, items = {} } -- Hunter Quiver (must not count as free normal slots)
    env.FireEvent("BAG_UPDATE_DELAYED") -- first payload after login -> baseline only!
    eq(ns.Tracker.GetStats().itemCopper, 0, "existing inventory on login not counted as loot")
    eq(ns.Tracker.GetFreeBagSlots(), 15, "quiver excluded from free bag slots")

    -- B) /reload mid-run preserves active run and does NOT double-count 5/h lockout slot
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 429
    env.state.instanceName = "Dire Maul"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.state.now = 1700000240 -- 4 min in
    eq(select(2, ns.Lockouts.GetSlots()), 1, "1 lockout before reload")
    env.FireEvent("PLAYER_LOGOUT") -- /reload (not Logout())

    local envR, nsR = stub.LoadAddon(addonDir, { now = 1700000245, savedDB = env.HIVEFarmDB })
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.state.instanceID = 429
    envR.state.instanceName = "Dire Maul"
    envR.FireEvent("ADDON_LOADED", "HIVEFarm")
    envR.FireEvent("PLAYER_LOGIN")
    envR.FireEvent("PLAYER_ENTERING_WORLD")
    envR.FireEvent("PLAYER_REGEN_DISABLED") -- next fight after /reload
    eq(select(2, nsR.Lockouts.GetSlots()), 1, "no duplicate lockout after /reload")
    eq(#nsR.Tracker.GetBestRuns(), 0, "run NOT prematurely saved as PB on /reload")
    eq(nsR.Tracker.GetRunState().elapsed, 240, "run timer resumed at 240s")

    -- C) Corpse run (exiting as ghost, walking back in) pauses run & does not burn a 2nd lockout
    envR.state.now = 1700000300 -- 5 min in
    envR.state.deadOrGhost = true
    envR.state.inInstance = false
    envR.state.instanceType = "none"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    eq(#nsR.Tracker.GetBestRuns(), 0, "corpse run exit does not finish run as PB")

    envR.state.now = 1700000360 -- 60s corpse walk
    envR.state.deadOrGhost = false
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    envR.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsR.Lockouts.GetSlots()), 1, "corpse run re-entry burns no duplicate lockout")
    eq(nsR.Tracker.GetRunState().elapsed, 295, "run timer paused during corpse walk and resumed cleanly")
end)

if failed > 0 then
    io.stderr:write(("\n%d passed, %d FAILED\n"):format(passed, failed))
    os.exit(1)
end
print(("HIVEFarm tests ok: %d/%d passed"):format(passed, passed))
