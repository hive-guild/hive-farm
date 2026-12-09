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

-- 1. Load-time silence, clean defaults & schema 1->2 migration
test("load-time silence, defaults and schema 1->2 migration", function()
    local env, ns = stub.LoadAddon(addonDir)
    eq(#env.state.frames, 1, "only boot driver at load time")
    env.FireEvent("ADDON_LOADED", "HIVEFarm")
    env.FireEvent("PLAYER_LOGIN")
    eq(ns.db.schema, 2, "schema 2")
    eq(ns.db.hud.shown, false, "HUD starts hidden by default on fresh install")
    eq(ns.db.tourSeen, false, "tourSeen starts false while first-launch tour is open")
    eq(ns.db.hud.mode, "compact", "compact tile is default HUD")
    eq(ns.db.hud.lockoutDisplay, "auto", "auto instance display is default")
    eq(ns.db.hud.dropAlert, true, "big-drop alert enabled by default")
    eq(ns.db.hud.dropAlertGold, 20, "20g big-drop threshold by default")
    eq(ns.db.prices.priority[1], "tsm", "TSM first in default priority")
    eq(ns.db.prices.priority[2], "auctionator", "Auctionator second")
    eq(ns.db.prices.enabled.vendor, true, "vendor always enabled")
    eq(ns.Tracker.GetStats().running, false, "fresh session starts calmly Ready/Idle")

    -- Old schema 1 DB with accidental login bag-scan gear gets wiped cleanly once
    local oldDB = {
        schema = 1,
        hud = { mode = "compact" },
        session = { running = true, itemCopper = 6520000, items = { fake = { count = 1 } } },
    }
    local _, nsM = boot({ savedDB = oldDB })
    eq(nsM.db.schema, 2, "migrated to schema 2")
    eq(nsM.db.hud.lockoutDisplay, "auto", "migration sets auto lockout display")
    eq(nsM.Tracker.GetStats().itemCopper, 0, "accidental v0.1.0 bag-scan session cleared")
    eq(nsM.Tracker.GetStats().running, false, "migrated session starts idle")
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
                    if link == bopLink then return 65000 end -- 6g 50s DE (after 5% cut: 61750 > 40000 vendor)
                    return nil
                end,
                GetAuctionAgeByItemLink = function() return 3 end, -- 3 days = stale
            },
        },
    }
    ns.Prices.OnAddonLoaded("Auctionator")

    local v, src, isAH, stale = ns.Prices.Evaluate(orbLink, 12811)
    eq(src, "TSM", "TSM wins when first")
    eq(v, 285000, "5% AH cut applied")
    eq(isAH, true, "marked as AH price")
    eq(stale, false, "TSM not flagged stale")

    ns.Prices.MovePriority(2, -1)
    local _
    v, src, _, stale = ns.Prices.Evaluate(orbLink, 12811)
    eq(src, "ATR", "Auctionator wins after moving to #1")
    eq(v, 266000, "Auctionator price with 5% cut")
    eq(stale, true, "3-day scan flagged stale")

    local bv, bsrc, bAH = ns.Prices.Evaluate(bopLink, 18377)
    eq(bsrc, "ATR-DE", "BoP uses disenchant over vendor")
    eq(bv, 61750, "BoP DE value respects 5% AH cut on mats")
    eq(bAH, false, "BoP never marked AH")

    local gv, gsrc = ns.Prices.Evaluate(grayLink, 9999)
    eq(gsrc, "VND", "gray trash uses vendor")
    eq(gv, 5000, "gray vendor price")

    env.Auctionator.API.v1.GetAuctionPriceByItemLink = function() error("boom") end
    ns.Prices.InvalidateCache()
    local fv, fsrc = ns.Prices.Evaluate(orbLink, 12811)
    eq(fsrc, "TSM", "pcall fallback to TSM when Auctionator errors")
    eq(fv, 285000, "TSM fallback value")

    -- Auctionator Disenchant ID fallback when GetDisenchantPriceByItemLink returns nil
    env.Auctionator.API.v1.GetDisenchantPriceByItemLink = function() return nil end
    env.Auctionator.API.v1.GetDisenchantPriceByItemID = function(_, id)
        if id == 18377 then return 80000 end
        return nil
    end
    local deVal, deSrc = ns.Prices.GetDisenchantValue(bopLink, 18377)
    eq(deSrc, "ATR-DE", "DE falls back to GetDisenchantPriceByItemID when Link returns nil")
    eq(deVal, 76000, "ID fallback DE value with 5% AH cut")

    assert(type(atrCallback) == "function", "RegisterForDBUpdate wired")
    atrCallback()
end)

-- 3. CHAT_MSG_LOOT & CHAT_MSG_MONEY (deDE + enUS + |cnIQ2:), never logs existing gear, 60s GPH ramp, repairs
test("CHAT_MSG_LOOT / CHAT_MSG_MONEY parsing, idle gear safety, 60s ramp and repairs", function()
    local env, ns = boot({ money = 500000, locale = "deDE" })
    local shardLink = "|cff0070dd|Hitem:14344::::::::60:::::::|h[Großer glänzender Splitter]|h|r"
    local namedColorLink = "|cnIQ2:|Hitem:15234::::::-19:999:60:::::::|h[Stiefel des Affen]|h|r"
    env.state.items[14344] = { name = "Großer glänzender Splitter", link = shardLink, quality = 3, icon = 132886, sellPrice = 10000, bindType = 0 }
    env.state.items[15234] = { name = "Stiefel des Affen", link = namedColorLink, quality = 2, icon = 132535, sellPrice = 8000, bindType = 2 }
    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == shardLink then return 40000 end
                    return 20000
                end,
            },
        },
    }
    ns.db.prices.deductAHCut = false

    -- Existing gear in bags on login MUST NEVER count as loot (even after BAG_UPDATE_DELAYED)
    env.state.bags[0] = {
        slots = 16,
        bagType = 0,
        items = { [1] = { itemID = 14344, stackCount = 5, hyperlink = shardLink } },
    }
    env.state.bags[1] = { slots = 18, bagType = 1, items = {} } -- Quiver excluded from free slots
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(ns.Tracker.GetStats().itemCopper, 0, "existing bag gear never logged on login")
    eq(ns.Tracker.GetFreeBagSlots(), 15, "quiver excluded from free bag slots")

    -- Loot arriving while session is Ready/Idle is ignored until user clicks Start
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. shardLink .. " x2.")
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold, 20 Silber, 10 Kupfer.")
    eq(ns.Tracker.GetStats().gross, 0, "idle session ignores loot until Start")

    -- Start session -> now loot & gold count!
    ns.Tracker.StartSession()
    env.state.now = env.state.now + 20 -- 20s elapsed -> 60s ramp prevents absurd spikes!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. shardLink .. " x2.")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. namedColorLink .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Thrall erhält Beute: " .. shardLink .. ".") -- party member loot -> ignored!
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 20 Gold, 0 Silber, 0 Kupfer.")

    local st = ns.Tracker.GetStats()
    eq(st.rawCopper, 200000, "20g raw gold from CHAT_MSG_MONEY")
    eq(st.itemCopper, 100000, "2x4g + 1x2g = 10g items (incl. |cnIQ2: link, excluding party member)")
    eq(st.gross, 300000, "30g gross")
    -- With 60s ramp at 20s elapsed: 30g * 3600 / 60 = 1800g/h (not 5400g/h!)
    eq(st.gph, 18000000, "60s GPH ramp prevents early spike")

    -- Advance to 30 min -> exact true GPH: 30g / 0.5h = 60g/h
    env.state.now = env.state.now + 1780
    eq(ns.Tracker.GetStats().gph, 600000, "60g/h after 30 min")

    -- Merchant repair tracked cleanly; vendor purchases (LOOT_ITEM_PUSHED_SELF) & sales MUST NOT inflate loot!
    local waterLink = "|cffffffff|Hitem:8766::::::::60:::::::|h[Morgentauwasser]|h|r"
    env.state.items[8766] = { name = "Morgentauwasser", link = waterLink, quality = 1, icon = 132794, sellPrice = 400, bindType = 0 }
    env.state.repairCost = 30000
    env.FireEvent("MERCHANT_SHOW")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Gegenstand: " .. waterLink .. " x20.")
    env.RepairAllItems(false)
    env.FireEvent("PLAYER_MONEY")
    env.state.money = env.state.money + 50000 -- selling vendor trash
    env.FireEvent("PLAYER_MONEY")
    env.FireEvent("MERCHANT_CLOSED")
    -- Also test 1s post-close grace window for delayed pushed message
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Gegenstand: " .. waterLink .. " x5.")
    st = ns.Tracker.GetStats()
    eq(st.repairCopper, 30000, "3g repair deducted")
    eq(st.net, 270000, "27g net after repair")
    eq(st.rawCopper, 200000, "vendor sale does not double-count raw gold")
    eq(st.itemCopper, 100000, "vendor water purchase ignored (not counted as loot)")

    -- Late GetRepairAllCost update fallback via hooked RepairAllItems
    env.state.now = env.state.now + 5
    env.state.repairCost = 20000
    env.FireEvent("MERCHANT_SHOW")
    -- Simulate server updating PLAYER_MONEY before GetRepairAllCost drops to 0
    if env.state.hooks.RepairAllItems then env.state.hooks.RepairAllItems(false) end
    env.state.money = env.state.money - 20000
    env.FireEvent("PLAYER_MONEY")
    env.FireEvent("MERCHANT_CLOSED")
    eq(ns.Tracker.GetStats().repairCopper, 50000, "late-updating repair cost still caught via RepairAllItems hook")

    -- Single-item repair (no RepairAllItems call) where UPDATE_INVENTORY_DURABILITY fires BEFORE PLAYER_MONEY
    env.state.now = env.state.now + 5
    env.state.repairCost = 15000
    env.FireEvent("MERCHANT_SHOW")
    env.state.repairCost = 5000 -- repaired one 1g item with cursor
    env.FireEvent("UPDATE_INVENTORY_DURABILITY")
    env.state.money = env.state.money - 10000
    env.FireEvent("PLAYER_MONEY")
    env.FireEvent("MERCHANT_CLOSED")
    eq(ns.Tracker.GetStats().repairCopper, 60000, "single-item repair caught when durability event precedes PLAYER_MONEY")

    -- Single-item repair in REVERSE order: PLAYER_MONEY fires BEFORE GetRepairAllCost / UPDATE_INVENTORY_DURABILITY updates!
    env.state.now = env.state.now + 5
    env.state.repairCost = 12000
    env.FireEvent("MERCHANT_SHOW")
    env.state.money = env.state.money - 4000
    env.FireEvent("PLAYER_MONEY") -- repairCost still stale (12000)
    env.state.repairCost = 8000   -- now updates 1 frame later
    env.FireEvent("UPDATE_INVENTORY_DURABILITY")
    env.FireEvent("MERCHANT_CLOSED")
    eq(ns.Tracker.GetStats().repairCopper, 64000, "single-item repair caught when PLAYER_MONEY precedes durability event")

    -- Force vendor override on shard -> survives re-drop!
    local shardKey = ns.Tracker.ItemKey(shardLink, 14344)
    ns.Tracker.ForceVendorItem(shardKey)
    eq(ns.Tracker.GetStats().itemCopper, 40000, "2x1g vendor + 2g boots = 4g")
    ns.Tracker.AddLootedItem(shardLink, 14344, 1)
    eq(ns.Tracker.GetStats().itemCopper, 50000, "forced vendor survives re-drop")
    ns.Tracker.RemoveItem(shardKey)
    eq(ns.Tracker.GetStats().itemCopper, 20000, "removed shard cleanly")

    -- Verify enUS CHAT_MSG_LOOT & CHAT_MSG_MONEY too
    local envEN, nsEN = boot({ locale = "enUS" })
    envEN.state.items[14344] = { name = "Large Brilliant Shard", link = shardLink, quality = 3, icon = 132886, sellPrice = 10000, bindType = 0 }
    nsEN.Tracker.StartSession()
    envEN.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. shardLink .. "x3.")
    envEN.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold, 24 Silver, 50 Copper")
    eq(nsEN.Tracker.GetStats().itemCopper, 30000, "enUS multi loot parsed")
    eq(nsEN.Tracker.GetStats().rawCopper, 12450, "enUS money loot parsed")
end)

-- 4. Silent session persistence across logout/login + explicit Pause
test("silent logout/login persistence when running and idle preservation", function()
    local env, ns = boot({ now = 1700000000, money = 100000 })
    ns.Tracker.StartSession()
    env.state.now = 1700000300 -- 5 min active
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")

    -- Pause for 60s -> elapsed does NOT advance and loot is ignored while paused
    ns.Tracker.PauseSession()
    eq(ns.Tracker.GetStats().running, false, "paused")
    env.state.now = 1700000360
    eq(ns.Tracker.GetElapsed(), 300, "paused time not counted")
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
    eq(ns.Tracker.GetStats().rawCopper, 50000, "loot ignored while paused")

    -- Resume -> counts again
    ns.Tracker.StartSession()
    env.state.now = 1700000420 -- +60s -> 360s active
    eq(ns.Tracker.GetElapsed(), 360, "active time 360s before logout")

    -- Logout, stay offline 120s (group reset / alt switch), log back in on fresh addon load
    env.FireEvent("PLAYER_LOGOUT")
    local persistedDB = env.HIVEFarmDB

    local env2, ns2 = boot({ now = 1700000540, savedDB = persistedDB, charName = "Resetpal" })
    eq(ns2.Tracker.GetStats().running, true, "active session silently resumes after relog")
    eq(ns2.Tracker.GetElapsed(), 360, "elapsed preserved without offline time")
    eq(ns2.Tracker.GetStats().rawCopper, 50000, "gold preserved")
    env2.state.now = 1700000600 -- +60s -> 420s
    eq(ns2.Tracker.GetElapsed(), 420, "timer continues smoothly after relog")
end)

-- 5. Async uncached item load & Big-Drop Toast (20g+)
test("async item load and 20g+ Big-Drop Toast", function()
    local env, ns = boot()
    local bigLink = "|cffa335ee|Hitem:14551::::::::60:::::::|h[Edgemaster's Handguards]|h|r"
    local smallLink = "|cffffffff|Hitem:2589::::::::60:::::::|h[Linen Cloth]|h|r"
    env.state.items[2589] = { name = "Linen Cloth", link = smallLink, quality = 1, icon = 132889, sellPrice = 100, bindType = 0 }
    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == bigLink then return 10000000 end -- 1000g
                    return 500
                end,
            },
        },
    }
    ns.db.prices.deductAHCut = false
    ns.Tracker.StartSession()

    -- Small drop (< 20g) does NOT trigger toast
    ns.Tracker.AddLootedItem(smallLink, 2589, 2)
    eq(env.HIVEFarmDropToast:IsShown(), false, "small drop does not show toast")

    -- Uncached big drop -> requests load, fires toast once ITEM_DATA_LOAD_RESULT arrives
    ns.Tracker.AddLootedItem(bigLink, 14551, 1)
    assert(env.state.requestedLoads[14551], "requested item data load")
    eq(env.HIVEFarmDropToast:IsShown(), false, "no toast before item data resolves")

    env.state.items[14551] = { name = "Edgemaster's Handguards", link = bigLink, quality = 4, icon = 132950, sellPrice = 20000, bindType = 0 }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 14551, true)
    local items = ns.Tracker.GetSortedItems()
    eq(items[1].name, "Edgemaster's Handguards", "name updated on async load")
    eq(items[1].totalValue, 10000000, "price updated")
    eq(env.HIVEFarmDropToast:IsShown(), true, "big-drop toast shown for 1000g drop")
    assert(#env.state.sounds >= 1, "coin sound played on big drop")

    -- Finish animation & verify /hf testdrop works too
    env.HIVEFarmDropToast.anim:Finish()
    eq(env.HIVEFarmDropToast:IsShown(), false, "toast hides on animation finish")
    ns.HandleSlash("testdrop")
    eq(env.HIVEFarmDropToast:IsShown(), true, "/hf testdrop shows preview toast")
end)

-- 6. Smart 1-Click Disenchant: gear safety, Epic protection, combat lockdown taint freedom, zero double-count
test("Smart 1-Click Disenchant safety, combat lockdown and post-cast accounting", function()
    -- Non-enchanter gets empty queue
    local _, nsNon = boot({ enchanter = false })
    eq(nsNon.Disenchant.IsEnchanter(), false, "non-enchanter detected")
    eq(#nsNon.Disenchant.GetQueue(), 0, "empty queue for non-enchanter")

    -- Enchanter setup
    local env, ns = boot({ enchanter = true, locale = "deDE" })
    ns.HUD.SetShown(true)
    local swapGear  = "|cff1eff00|Hitem:10001::::::::60:::::::|h[Naturresi-Umhang]|h|r"
    local lootGreen = "|cff1eff00|Hitem:10002::::::-19:111:60:::::::|h[Grüne Stiefel]|h|r"
    local lootBlue  = "|cff0070dd|Hitem:10003::::::::60:::::::|h[Blauer Streitkolben]|h|r"
    local lootEpic  = "|cffa335ee|Hitem:10004::::::::60:::::::|h[Epische Klinge]|h|r"
    local lootAH    = "|cff1eff00|Hitem:10005::::::::60:::::::|h[Wertvolle BoE-Hose]|h|r"

    env.state.items[10001] = { id = 10001, name = "Naturresi-Umhang", link = swapGear, quality = 2, icon = 133765, sellPrice = 5000, bindType = 2, classID = 4 }
    env.state.items[10002] = { id = 10002, name = "Grüne Stiefel", link = lootGreen, quality = 2, icon = 132535, sellPrice = 8000, bindType = 2, classID = 4 }
    env.state.items[10003] = { id = 10003, name = "Blauer Streitkolben", link = lootBlue, quality = 3, icon = 133045, sellPrice = 15000, bindType = 1, classID = 2 }
    env.state.items[10004] = { id = 10004, name = "Epische Klinge", link = lootEpic, quality = 4, icon = 135320, sellPrice = 20000, bindType = 1, classID = 2 }
    env.state.items[10005] = { id = 10005, name = "Wertvolle BoE-Hose", link = lootAH, quality = 2, icon = 134580, sellPrice = 8000, bindType = 2, classID = 4 }

    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == lootAH then return 120000 end -- 12g AH > 2g DE -> must NOT DE!
                    return 9000
                end,
                GetDisenchantPriceByItemLink = function(_, l)
                    if l == swapGear then return 80000 end  -- swap gear -> MUST BE IGNORED
                    if l == lootGreen then return 25000 end -- 2.5g DE vs 0.9g AH -> +1.6g gain
                    if l == lootBlue then return 50000 end  -- 5g DE vs 1.5g vendor -> +3.5g gain (highest!)
                    if l == lootEpic then return 90000 end  -- Epic -> MUST BE PROTECTED
                    if l == lootAH then return 20000 end    -- 2g DE < 12g AH -> MUST NOT DE
                    return nil
                end,
            },
        },
    }
    ns.db.prices.deductAHCut = false

    -- Pre-session swap gear is ALREADY in bag 0 slot 1 before clicking Start
    env.state.bags[0] = {
        slots = 16,
        bagType = 0,
        items = {
            [1] = { itemID = 10001, stackCount = 1, hyperlink = swapGear },
        },
    }

    ns.Tracker.StartSession()

    -- Now loot 4 items during session and put them in bags
    env.state.bags[0].items[2] = { itemID = 10002, stackCount = 1, hyperlink = lootGreen }
    env.state.bags[0].items[3] = { itemID = 10003, stackCount = 1, hyperlink = lootBlue }
    env.state.bags[0].items[4] = { itemID = 10004, stackCount = 1, hyperlink = lootEpic }
    env.state.bags[0].items[5] = { itemID = 10005, stackCount = 1, hyperlink = lootAH }

    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lootGreen .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lootBlue .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lootEpic .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lootAH .. ".")
    env.FireEvent("BAG_UPDATE_DELAYED")

    local q, gain = ns.Disenchant.GetQueue()
    eq(#q, 2, "only profitable Green & Blue session loot queued (swap gear, Epic & high-AH BoE excluded)")
    eq(q[1].id, 10003, "highest DE gain (Blue mace) sorted first")
    eq(q[2].id, 10002, "second highest DE gain (Green boots) sorted second")
    eq(gain, (50000 - 15000) + (25000 - 9000), "exact total DE gain computed")

    -- Verify secure HUD overlay button armed with macro and SecureStateDriver
    local hudBtn = env.HIVEFarmHUDDisenchantBtn
    eq(hudBtn:IsShown(), true, "HUD DE overlay shown out of combat")
    eq(hudBtn:GetAttribute("type1"), "macro", "secure macro attribute set")
    eq(hudBtn:GetAttribute("macrotext1"), "/cast Entzaubern\n/use 0 3", "exact localized DE macro")
    assert(env.state.stateDrivers[hudBtn] and env.state.stateDrivers[hudBtn].cond == "[combat] hide; show",
        "SecureStateDriver auto-hides DE button in combat")

    -- Open Window -> Window DE overlay armed too
    ns.Window.Show("session")
    local winBtn = env.HIVEFarmWinDisenchantBtn
    eq(winBtn:IsShown(), true, "Window DE overlay shown on session tab")

    -- COMBAT LOCKDOWN TEST: every HUD & Window mutation must succeed with ZERO ADDON_ACTION_BLOCKED!
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    ns.Window.SelectTab("hud")
    ns.Window.Toggle() -- close Window in combat (simulates ESC)
    ns.HUD.SwapMode()  -- swap HUD in combat
    ns.HUD.SwapMode()  -- swap back in combat
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lootGreen .. ".")
    eq(env.HIVEFarmHUD:IsMouseEnabled(), false, "HUD click-through works cleanly in combat")

    -- Leave combat -> deferred overlays reconcile cleanly
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(winBtn:IsShown(), false, "closed Window DE overlay stays hidden after combat")
    eq(hudBtn:IsShown(), true, "HUD DE overlay re-armed after combat")

    -- Simulate clicking DE button & spell succeeding -> item decremented cleanly (zero double-counting)
    local beforeCount = ns.db.session.items[ns.Tracker.ItemKey(lootBlue, 10003)].count
    eq(beforeCount, 1, "1 blue mace before DE")
    hudBtn:Click("LeftButton")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 13262)
    env.state.bags[0].items[3] = nil
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(ns.db.session.items[ns.Tracker.ItemKey(lootBlue, 10003)], nil, "disenchanted mace removed from session loot")

    -- Right-click skips remaining green boots
    hudBtn:Click("RightButton")
    eq(#ns.Disenchant.GetQueue(), 0, "right-click skips item from DE queue")
    eq(hudBtn:IsShown(), false, "DE button hides when queue empties")
end)

-- 7. 5/h Forever instance lockouts, fast-path prune & ResetInstances guards
test("5/h Forever lockouts, rolling window and reset guards", function()
    local env, ns = boot({ now = 1700000000 })

    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 429
    env.state.instanceName = "Dire Maul"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    local _, count = ns.Lockouts.GetSlots()
    eq(count, 0, "entering without activity burns 0 slots")

    env.FireEvent("PLAYER_REGEN_DISABLED")
    _, count = ns.Lockouts.GetSlots()
    eq(count, 1, "activity burns 1 slot")

    -- Fast-path Prune returns exact same table reference when already sorted & valid
    local ref1 = ns.db.lockouts
    local ref2 = ns.Lockouts.Prune(env.state.now)
    eq(ref1, ref2, "Prune zero-allocation fast-path keeps table identity")

    local okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "cannot reset inside")
    eq(reason, "inside", "inside reason")

    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    local okCall = ns.Lockouts.TriggerReset(false)
    eq(okCall, true, "reset call dispatched outside")
    eq(env.state.resetCalls, 1, "ResetInstances called once")

    -- Failed group reset ("players still inside") MUST keep activeInstance intact (no duplicate slot on re-enter!)
    env.FireEvent("CHAT_MSG_SYSTEM", "Cannot reset Dire Maul. There are players still inside the instance.")
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, ns.Lockouts.GetSlots()), 1, "failed reset does not cause duplicate lockout on re-enter")

    -- Step out again and receive genuine INSTANCE_RESET_SUCCESS -> clears activeInstance cleanly
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    ns.Lockouts.TriggerReset(false)
    env.FireEvent("CHAT_MSG_SYSTEM", "Dire Maul has been reset.")
    eq(ns.db.activeInstances[ns.CharKey()], nil, "genuine reset clears character activeInstance")

    -- Per-character activeInstances: Char A enters Dire Maul (slot 1), switches to Char B without reset -> slot 2!
    local envA, nsA = boot({ now = 1700000000, charName = "CharA" })
    envA.state.inInstance = true
    envA.state.instanceType = "party"
    envA.state.instanceID = 429
    envA.state.instanceName = "Dire Maul"
    envA.FireEvent("ZONE_CHANGED_NEW_AREA")
    envA.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsA.Lockouts.GetSlots()), 1, "CharA burns slot 1")
    local sharedDB = envA.HIVEFarmDB

    local envB, nsB = boot({ now = 1700000120, charName = "CharB", savedDB = sharedDB, skipWorld = true })
    envB.state.inInstance = true
    envB.state.instanceType = "party"
    envB.state.instanceID = 429
    envB.state.instanceName = "Dire Maul"
    envB.FireEvent("PLAYER_ENTERING_WORLD")
    envB.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsB.Lockouts.GetSlots()), 2, "CharB entering same instance without reset burns slot 2")

    -- Non-leader in group: normal vendor/mail walk-out without reset MUST NOT burn a false lockout slot,
    -- while an offline group logout-reset (offline >= 10s while leader resets) cleanly counts the new slot!
    envB.state.inGroup = true
    envB.state.isLeader = false
    envB.state.now = envB.state.now + 120
    envB.state.inInstance = false
    envB.state.instanceType = "none"
    envB.FireEvent("ZONE_CHANGED_NEW_AREA") -- vendor trip outside (no reset!)
    envB.state.now = envB.state.now + 30
    envB.state.inInstance = true
    envB.state.instanceType = "party"
    envB.FireEvent("ZONE_CHANGED_NEW_AREA")
    envB.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsB.Lockouts.GetSlots()), 2, "non-leader vendor trip burns no false lockout slot")

    -- Group logout-reset while offline >= 10s -> leader resets while non-leader is logged out -> counts slot 3 on re-entry
    envB.state.now = envB.state.now + 180
    envB.FireEvent("PLAYER_LOGOUT")
    local savedGroupDB = envB.HIVEFarmDB
    local envB2, nsB2 = boot({ now = envB.state.now + 25, charName = "CharB", savedDB = savedGroupDB, skipWorld = true })
    envB2.state.inGroup = true
    envB2.state.isLeader = false
    envB2.state.inInstance = false
    envB2.state.instanceType = "none"
    envB2.FireEvent("PLAYER_ENTERING_WORLD") -- logged back in outside after leader reset
    envB2.state.inInstance = true
    envB2.state.instanceType = "party"
    envB2.state.instanceID = 429
    envB2.state.instanceName = "Dire Maul"
    envB2.FireEvent("ZONE_CHANGED_NEW_AREA")
    envB2.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsB2.Lockouts.GetSlots()), 3, "non-leader offline group logout-reset counts slot 3 cleanly")

    -- Group leader reset broadcast (instance-scoped) + online non-leader sync via CHAT_MSG_ADDON
    local envLead, nsLead = boot({ now = 1700001000, charName = "LeadChar" })
    envLead.state.inGroup = true
    envLead.state.isLeader = true
    envLead.state.inInstance = true
    envLead.state.instanceType = "party"
    envLead.state.instanceID = 429
    envLead.state.instanceName = "Dire Maul"
    envLead.FireEvent("ZONE_CHANGED_NEW_AREA")
    envLead.FireEvent("PLAYER_REGEN_DISABLED")
    envLead.state.inInstance = false
    envLead.state.instanceType = "none"
    envLead.FireEvent("ZONE_CHANGED_NEW_AREA")
    assert(envLead.state.addonPrefixes.HIVEFarm, "HIVEFarm addon prefix registered on login")

    -- Leader resets a DIFFERENT old instance (Stratholme) while activeInstance is Dire Maul -> Dire Maul stays intact!
    envLead.FireEvent("CHAT_MSG_SYSTEM", "Stratholme has been reset.")
    assert(nsLead.db.activeInstances[nsLead.CharKey()] ~= nil, "leader reset of other instance X keeps active Y")
    eq(envLead.state.addonMessages[1].msg, "RESET:329:Stratholme", "broadcast resolves known instanceID even for non-active X")

    -- Leader resets actual Dire Maul -> clears leader activeInstance and sends ID + name!
    envLead.FireEvent("CHAT_MSG_SYSTEM", "Dire Maul has been reset.")
    eq(nsLead.db.activeInstances[nsLead.CharKey()], nil, "leader reset of Dire Maul clears own activeInstance")
    eq(#envLead.state.addonMessages, 2, "leader broadcasts second RESET over PARTY addon channel")
    eq(envLead.state.addonMessages[2].msg, "RESET:429:Dire Maul", "broadcast carries instanceID + name")
    eq(envLead.state.addonMessages[2].channel, "PARTY", "broadcast channel is PARTY")

    -- Leader's own echo MUST be ignored (no double INSTANCES_RESET)
    local echoFired = 0
    nsLead.On("INSTANCES_RESET", function() echoFired = echoFired + 1 end)
    envLead.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:429:Dire Maul", "PARTY", "LeadChar-ForeverEU")
    eq(echoFired, 0, "leader ignores own addon message echo")

    -- Online non-leader standing outside receives leader's RESET addon messages
    envB2.state.now = envB2.state.now + 120
    envB2.state.partyUnits.party1 = { name = "LeadChar", realm = "ForeverEU", isLeader = true }
    envB2.state.partyUnits.party2 = { name = "RandomGuy", realm = "ForeverEU", isLeader = false }

    -- While STILL INSIDE Dire Maul, addon RESET MUST be ignored!
    envB2.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:429:Dire Maul", "PARTY", "LeadChar-ForeverEU")
    assert(nsB2.db.activeInstances[nsB2.CharKey()] ~= nil, "addon RESET ignored while recipient is inside instance")

    -- Step outside
    envB2.state.inInstance = false
    envB2.state.instanceType = "none"
    envB2.FireEvent("ZONE_CHANGED_NEW_AREA")

    -- Spoofed RESET from non-leader party member MUST be ignored
    envB2.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:429:Dire Maul", "PARTY", "RandomGuy-ForeverEU")
    assert(nsB2.db.activeInstances[nsB2.CharKey()] ~= nil, "spoofed non-leader RESET ignored")

    -- Leader resetting DIFFERENT instance X (Stratholme) MUST NOT clear non-leader's active Dire Maul (Y)!
    envB2.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:329:Stratholme", "PARTY", "LeadChar-ForeverEU")
    assert(nsB2.db.activeInstances[nsB2.CharKey()] ~= nil, "leader reset of instance X preserves active instance Y")

    -- Genuine cross-locale RESET matching instanceID 429 clears activeInstance -> re-entering burns slot 4!
    envB2.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:429:Düsterbruch", "PARTY", "LeadChar-ForeverEU")
    eq(nsB2.db.activeInstances[nsB2.CharKey()], nil, "leader addon RESET matching instanceID clears non-leader activeInstance")
    envB2.state.inInstance = true
    envB2.state.instanceType = "party"
    envB2.FireEvent("ZONE_CHANGED_NEW_AREA")
    envB2.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsB2.Lockouts.GetSlots()), 4, "online non-leader counts slot 4 cleanly after leader addon RESET")

    -- RAID channel with raid1..raidN leader verification
    envB2.state.inInstance = false
    envB2.state.instanceType = "none"
    envB2.state.inGroup = false
    envB2.state.inRaid = true
    envB2.state.partyUnits.raid1 = { name = "RaidLead", realm = "ForeverEU", isLeader = true }
    envB2.FireEvent("ZONE_CHANGED_NEW_AREA")
    envB2.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:429:Dire Maul", "RAID", "RaidLead-ForeverEU")
    eq(nsB2.db.activeInstances[nsB2.CharKey()], nil, "RAID channel leader RESET clears activeInstance")

    -- Fresh reset-alt leader (NO activeInstance, enUS client) resetting Dire Maul -> resolves 429 -> clears deDE teammate!
    local envAlt = boot({ now = 1700001500, charName = "ResetAlt", locale = "enUS" })
    envAlt.state.inGroup = true
    envAlt.state.isLeader = true
    envAlt.FireEvent("CHAT_MSG_SYSTEM", "Dire Maul has been reset.")
    eq(envAlt.state.addonMessages[1].msg, "RESET:429:Dire Maul", "reset-alt without activeInstance resolves Dire Maul ID 429")

    local envDE, nsDE = boot({ now = 1700001500, charName = "DeMate", locale = "deDE" })
    envDE.state.inGroup = true
    envDE.state.isLeader = false
    envDE.state.partyUnits.party1 = { name = "ResetAlt", realm = "ForeverEU", isLeader = true }
    envDE.state.inInstance = true
    envDE.state.instanceType = "party"
    envDE.state.instanceID = 429
    envDE.state.instanceName = "Düsterbruch"
    envDE.FireEvent("ZONE_CHANGED_NEW_AREA")
    envDE.FireEvent("PLAYER_REGEN_DISABLED")
    envDE.state.inInstance = false
    envDE.state.instanceType = "none"
    envDE.FireEvent("ZONE_CHANGED_NEW_AREA")
    envDE.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", envAlt.state.addonMessages[1].msg, "PARTY", "ResetAlt-ForeverEU")
    eq(nsDE.db.activeInstances[nsDE.CharKey()], nil, "deDE teammate clears Düsterbruch from enUS reset-alt broadcast")

    -- Name-only fallback when sentID == 0 (unknown custom instance): matching name clears, different name preserves
    envDE.state.inInstance = true
    envDE.state.instanceType = "party"
    envDE.state.instanceID = 9999
    envDE.state.instanceName = "Karazhan Crypt"
    envDE.FireEvent("ZONE_CHANGED_NEW_AREA")
    envDE.FireEvent("PLAYER_REGEN_DISABLED")
    envDE.state.inInstance = false
    envDE.state.instanceType = "none"
    envDE.FireEvent("ZONE_CHANGED_NEW_AREA")
    envDE.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:0:Other Crypt", "PARTY", "ResetAlt-ForeverEU")
    assert(nsDE.db.activeInstances[nsDE.CharKey()] ~= nil, "ID 0 with mismatched name keeps activeInstance")
    envDE.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:0:Karazhan Crypt", "PARTY", "ResetAlt-ForeverEU")
    eq(nsDE.db.activeInstances[nsDE.CharKey()], nil, "ID 0 with matching name clears activeInstance")

    env.state.combat = true
    okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "combat blocks reset")
    eq(reason, "combat", "combat reason")
    env.state.combat = false

    env.state.inGroup = true
    env.state.isLeader = false
    okR, reason = ns.Lockouts.CanReset(false)
    eq(okR, false, "non-leader blocked")
    eq(reason, "leader", "leader reason")
    env.state.inGroup = false
    env.state.isLeader = true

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
    eq(ns.Lockouts.CanReset(true), true, "shift override allowed")

    env.state.now = 1700003601
    local _, c4, free1 = ns.Lockouts.GetSlots()
    eq(c4, 4, "oldest slot pruned after 1 hour")
    eq(free1, 1, "1 free slot")
end)

-- 8. Instance Run Timer & Personal Best (PB), including group logout-reset
test("instance run timer, personal best comparison and group logout-reset", function()
    local env, ns = boot({ now = 1700000000 })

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

    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    local bests = ns.Tracker.GetBestRuns()
    eq(#bests, 1, "1 instance PB saved")
    eq(bests[1].bestSec, 480, "PB is 480s")

    ns.Lockouts.TriggerReset(false)
    env.FireEvent("CHAT_MSG_SYSTEM", "Dire Maul has been reset.")
    env.state.now = 1700000500
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("LOOT_OPENED")
    env.state.now = 1700000920
    local r2 = ns.Tracker.GetRunState()
    eq(r2.pace, "ahead", "ahead of PB")
    eq(r2.delta, -60, "60s faster than PB")

    env.Logout()
    env.FireEvent("PLAYER_LOGOUT")
    local savedDB = env.HIVEFarmDB

    local _, ns2 = boot({ now = 1700000950, savedDB = savedDB })
    local bests2 = ns2.Tracker.GetBestRuns()
    eq(bests2[1].bestSec, 420, "new PB 420s recorded cleanly without offline time")
    eq(bests2[1].count, 2, "2 runs completed")

    ns2.Tracker.StartRun(429, "Dire Maul", 1700001000)
    ns2.Tracker.MarkRunActivity()
    ns2.Tracker.FinishRun(1700001010)
    eq(ns2.Tracker.GetBestRuns()[1].bestSec, 420, "10s run ignored for PB")

    ns2.Tracker.ClearBestRun(bests2[1].key)
    eq(#ns2.Tracker.GetBestRuns(), 0, "PB cleared")
end)

-- 9. HUD controls: Swap, direct Hide, Auto lockouts, Frameless legibility, Window & Minimap
test("HUD swap, hide, auto lockouts, frameless legibility, window and minimap", function()
    local env, ns = boot()
    eq(ns.db.hud.mode, "compact", "starts compact")
    eq(env.HIVEFarmHUD:IsShown(), false, "HUD starts hidden on fresh install")
    ns.HandleSlash("show")
    eq(env.HIVEFarmHUD:IsShown(), true, "/hf show reveals HUD")
    ns.HUD.SwapMode()
    eq(ns.db.hud.mode, "micro", "swapped to micro")
    ns.HUD.SwapMode()
    eq(ns.db.hud.mode, "compact", "swapped back to compact")

    -- Direct Hide & Show
    ns.HUD.SetShown(false)
    eq(env.HIVEFarmHUD:IsShown(), false, "HUD hidden directly")
    ns.HandleSlash("show")
    eq(env.HIVEFarmHUD:IsShown(), true, "/hf show restores HUD")

    -- Frameless + scale + lockoutDisplay modes
    ns.db.hud.frameless = true
    ns.db.hud.scale = 0.85
    ns.db.hud.lockoutDisplay = "always"
    ns.HUD.Refresh()
    ns.db.hud.frameless = false
    ns.db.hud.lockoutDisplay = "off"
    ns.HUD.Refresh()

    -- Idle 1s ticker runs cleanly with zero errors
    assert(#env.state.tickers >= 1, "1s HUD ticker registered")
    env.state.tickers[1].cb()

    -- Window & all 4 tabs
    ns.Window.Toggle()
    eq(env.HIVEFarmWindow:IsShown(), true, "window opens")
    ns.Window.SelectTab("stats")
    ns.Window.SelectTab("prices")
    ns.Window.SelectTab("hud")
    ns.Window.SelectTab("session")
    ns.Window.Toggle()
    eq(env.HIVEFarmWindow:IsShown(), false, "window closes")

    -- Slash commands & AddonCompartment
    ns.HandleSlash("start")
    eq(ns.Tracker.GetStats().running, true, "/hf start begins session")
    ns.HandleSlash("pause")
    eq(ns.Tracker.GetStats().running, false, "/hf pause pauses session")
    ns.HandleSlash("swap")
    eq(ns.db.hud.mode, "micro", "slash swap works")
    env.HIVEFarm_OnAddonCompartmentClick(nil, "RightButton")
    eq(env.HIVEFarmWindow:IsShown(), true, "compartment right-click opens window")

    -- Mouse dragging & sliders clickable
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

-- 10. Reload mid-run & corpse-run regressions
test("regressions: /reload mid-run and corpse-run", function()
    local env, ns = boot({ now = 1700000000 })
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 429
    env.state.instanceName = "Dire Maul"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.state.now = 1700000240 -- 4 min in
    eq(select(2, ns.Lockouts.GetSlots()), 1, "1 lockout before reload")
    env.FireEvent("PLAYER_LOGOUT")

    local envR, nsR = stub.LoadAddon(addonDir, { now = 1700000245, savedDB = env.HIVEFarmDB })
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.state.instanceID = 429
    envR.state.instanceName = "Dire Maul"
    envR.FireEvent("ADDON_LOADED", "HIVEFarm")
    envR.FireEvent("PLAYER_LOGIN")
    envR.FireEvent("PLAYER_ENTERING_WORLD")
    envR.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsR.Lockouts.GetSlots()), 1, "no duplicate lockout after /reload")
    eq(#nsR.Tracker.GetBestRuns(), 0, "run NOT prematurely saved as PB on /reload")
    eq(nsR.Tracker.GetRunState().elapsed, 240, "run timer resumed at 240s")

    envR.state.now = 1700000300
    envR.state.deadOrGhost = true
    envR.state.inInstance = false
    envR.state.instanceType = "none"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    eq(#nsR.Tracker.GetBestRuns(), 0, "corpse run exit does not finish run as PB")

    envR.state.now = 1700000360
    envR.state.deadOrGhost = false
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    envR.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, nsR.Lockouts.GetSlots()), 1, "corpse run re-entry burns no duplicate lockout")
    eq(nsR.Tracker.GetRunState().elapsed, 295, "run timer paused during corpse walk and resumed cleanly")
end)

-- 11. Lifetime stats: safe gold vs AH estimate*, instance vs world breakdown, drift-free commit
test("lifetime stats: safe vs AH* split, instance/world breakdown and drift-free commit", function()
    local env, ns = boot({ now = 1700000000, locale = "deDE" })
    local grayLink = "|cff9d9d9d|Hitem:9001::::::::60:::::::|h[Graues Leder]|h|r"
    local orbLink  = "|cffffffff|Hitem:12811::::::::60:::::::|h[Rechtschaffene Kugel]|h|r"
    env.state.items[9001]  = { name = "Graues Leder", link = grayLink, quality = 0, icon = 134100, sellPrice = 20000, bindType = 0 }
    env.state.items[12811] = { name = "Rechtschaffene Kugel", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0 }
    env.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 300000 end } } }
    ns.db.prices.deductAHCut = false

    -- Farm in Open World (Winterspring): 5g raw + 2g vendor gray
    env.state.zoneName = "Winterspring"
    ns.Tracker.StartSession()
    env.state.now = 1700000300 -- 5 min
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. grayLink .. ".")

    -- Enter Stratholme instance: 10g raw + 30g AH orb + complete run
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 329
    env.state.instanceName = "Stratholme"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.state.now = 1700000600 -- +5 min (total 10 min)
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED_NEW_AREA") -- finishes Stratholme run

    -- Live check BEFORE session reset (committed + active session seamlessly combined)
    local lt = ns.Tracker.GetLifetimeStats()
    eq(lt.confirmed, 170000, "15g raw + 2g vendor = 17g confirmed safe gold")
    eq(lt.ahEstCopper, 300000, "30g AH estimate*")
    eq(lt.total, 470000, "47g total*")
    eq(lt.hasAH, true, "asterisk flag true when AH estimate > 0")
    eq(lt.elapsed, 600, "10 min active farm time")
    eq(#lt.zones, 2, "2 zones recorded (Stratholme + Winterspring)")
    eq(lt.zones[1].name, "Stratholme", "Stratholme sorted first (40g > 7g)")
    eq(lt.zones[1].isInstance, true, "Stratholme marked as instance")
    eq(lt.zones[1].runs, 1, "1 completed Stratholme run")
    eq(lt.zones[2].name, "Winterspring", "Winterspring sorted second")
    eq(lt.zones[2].isInstance, false, "Winterspring marked as open world")

    -- Instances-only filter
    local ltInst = ns.Tracker.GetLifetimeStats(nil, true)
    eq(#ltInst.zones, 1, "instances-only filter shows only Stratholme")

    -- Reset session commits cleanly with ZERO double-counting!
    ns.Tracker.ResetSession(false)
    local ltAfter = ns.Tracker.GetLifetimeStats()
    eq(ltAfter.confirmed, 170000, "confirmed preserved identically after session reset")
    eq(ltAfter.ahEstCopper, 300000, "AH estimate preserved identically after session reset")
    eq(ltAfter.total, 470000, "zero double-counting on commit")

    -- Stats tab renders cleanly with populated data
    ns.Window.Show("stats")
    eq(env.HIVEFarmWindow:IsShown(), true, "stats tab opens cleanly")

    -- Clear lifetime stats
    ns.Tracker.ResetLifetime()
    local ltCleared = ns.Tracker.GetLifetimeStats()
    eq(ltCleared.total, 0, "lifetime cleared to 0")
    eq(#ltCleared.zones, 0, "lifetime zones cleared")
end)

-- 12. Spot comparison (#2): zone elapsed across transitions/pause/logout/commit, GPH/SafeGPH sorting, avg/run & 5/h cap
test("spot comparison (#2): zone elapsed, live time, sorting, avg/run and 5/h cap", function()
    local env, ns = boot({ now = 1700000000, locale = "deDE" })
    local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Rechtschaffene Kugel]|h|r"
    env.state.items[12811] = { name = "Rechtschaffene Kugel", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0, classID = 7 }
    env.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 400000 end } } } -- 40g AH
    ns.db.prices.deductAHCut = false

    -- Spot A: Winterspring (Open World) — 1800s (30 min), 45g safe raw gold => total 45g, gph 90g/h, safeGph 90g/h
    env.state.zoneName = "Winterspring"
    ns.Tracker.StartSession()
    env.state.now = 1700000600 -- +10 min active
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 20 Gold.")

    -- Pause for 5 min (must NOT add to Winterspring elapsed!)
    ns.Tracker.PauseSession()
    env.state.now = 1700000900
    eq(ns.Tracker.GetLifetimeStats().zones[1].elapsed, 600, "paused time excluded from zone elapsed")

    -- Resume for 10 min, then logout for 5 min (offline time must NOT add to zone elapsed!)
    ns.Tracker.StartSession()
    env.state.now = 1700001500 -- +10 min -> 1200s Winterspring
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 25 Gold.")
    env.FireEvent("PLAYER_LOGOUT")
    local persisted = env.HIVEFarmDB

    local env2, ns2 = boot({ now = 1700001800, savedDB = persisted, locale = "deDE" })
    env2.state.items[12811] = env.state.items[12811]
    env2.Auctionator = env.Auctionator
    env2.state.zoneName = "Winterspring"
    -- Farm 10 more min live in Winterspring -> 1800s total (30 min)
    env2.state.now = 1700002400
    local liveWS = ns2.Tracker.GetLifetimeStats().zones[1]
    eq(liveWS.elapsed, 1800, "live zone elapsed combines persisted + resumed time without offline gap")
    eq(liveWS.gph, 900000, "Winterspring 45g / 0.5h = 90g/h")
    eq(liveWS.safeGph, 900000, "Winterspring 45g safe / 0.5h = 90g/h")

    -- Spot B: Dire Maul (fast 6-min runs) — 2 runs x 360s = 720s (12 min), 2g raw + 40g AH = 42g total
    -- => gph = 42g * 3600 / 720 = 210g/h, safeGph = 2g * 3600 / 720 = 10g/h
    -- => avgPerRun = 21g, avgRunSec = 360s, cap5 = 5 * 21g = 105g/h => capGph = min(210g, 105g) = 105g/h!
    env2.state.inInstance = true
    env2.state.instanceType = "party"
    env2.state.instanceID = 429
    env2.state.instanceName = "Dire Maul"
    env2.FireEvent("ZONE_CHANGED_NEW_AREA")
    env2.FireEvent("PLAYER_REGEN_DISABLED")
    env2.state.now = 1700002760 -- +360s (run 1)
    env2.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
    env2.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    env2.state.inInstance = false
    env2.state.instanceType = "none"
    env2.FireEvent("ZONE_CHANGED_NEW_AREA") -- finish run 1 (360s)

    ns2.Lockouts.TriggerReset(false)
    env2.FireEvent("CHAT_MSG_SYSTEM", "Dire Maul has been reset.")
    env2.state.inInstance = true
    env2.state.instanceType = "party"
    env2.FireEvent("ZONE_CHANGED_NEW_AREA")
    env2.FireEvent("PLAYER_REGEN_DISABLED")
    env2.state.now = 1700003120 -- +360s (run 2)
    env2.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 1 Gold.")
    env2.state.inInstance = false
    env2.state.instanceType = "none"
    env2.FireEvent("ZONE_CHANGED_NEW_AREA") -- finish run 2 (360s)

    -- Spot C: Stratholme (slow 20-min run) — 1 run of 1200s (20 min), 30g raw => total 30g, gph 90g/h, safeGph 90g/h
    -- => avgPerRun = 30g, cap5 = 150g/h => capGph = min(90g, 150g) = 90g/h (not cap-limited!)
    env2.state.inInstance = true
    env2.state.instanceType = "party"
    env2.state.instanceID = 329
    env2.state.instanceName = "Stratholme"
    env2.FireEvent("ZONE_CHANGED_NEW_AREA")
    env2.FireEvent("PLAYER_REGEN_DISABLED")
    env2.state.now = 1700004320 -- +1200s (1 run)
    env2.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 30 Gold.")
    env2.state.inInstance = false
    env2.state.instanceType = "none"
    env2.FireEvent("ZONE_CHANGED_NEW_AREA") -- finish Stratholme run (1200s)

    -- Sort by "total" (default): Winterspring (45g) > Dire Maul (42g) > Stratholme (30g)
    local byTotal = ns2.Tracker.GetLifetimeStats(nil, false, "total")
    eq(#byTotal.zones, 3, "3 spots recorded")
    eq(byTotal.zones[1].name, "Winterspring", "total sort #1: Winterspring (45g)")
    eq(byTotal.zones[2].name, "Dire Maul", "total sort #2: Dire Maul (42g)")
    eq(byTotal.zones[3].name, "Stratholme", "total sort #3: Stratholme (30g)")

    -- Verify Dire Maul instance metrics (fast 6-min runs -> capped at 5x avgPerRun)
    local dm = byTotal.zones[2]
    eq(dm.elapsed, 720, "Dire Maul elapsed 720s")
    eq(dm.runs, 2, "Dire Maul 2 runs")
    eq(dm.avgPerRun, 210000, "Dire Maul avgPerRun 21g")
    eq(dm.avgRunSec, 360, "Dire Maul avgRunSec 360s")
    eq(dm.gph, 2100000, "Dire Maul raw GPH 210g/h")
    eq(dm.safeGph, 100000, "Dire Maul safe GPH 10g/h")
    eq(dm.capGph, 1050000, "Dire Maul effective 5/h cap GPH = min(210g, 5*21g) = 105g/h")

    -- Verify Stratholme instance metrics (slow 20-min run -> NOT cap-limited)
    local strat = byTotal.zones[3]
    eq(strat.elapsed, 1200, "Stratholme elapsed 1200s")
    eq(strat.avgPerRun, 300000, "Stratholme avgPerRun 30g")
    eq(strat.avgRunSec, 1200, "Stratholme avgRunSec 1200s")
    eq(strat.gph, 900000, "Stratholme GPH 90g/h")
    eq(strat.capGph, 900000, "Stratholme capGph = min(90g, 150g) = 90g/h")

    -- Sort by "gph": Dire Maul (210g/h) > Winterspring (90g/h, tiebreak 45g) > Stratholme (90g/h, tiebreak 30g)
    local byGph = ns2.Tracker.GetLifetimeStats(nil, false, "gph")
    eq(byGph.zones[1].name, "Dire Maul", "gph sort #1: Dire Maul (210g/h)")
    eq(byGph.zones[2].name, "Winterspring", "gph sort #2: Winterspring (90g/h, higher total tie-breaker)")
    eq(byGph.zones[3].name, "Stratholme", "gph sort #3: Stratholme (90g/h)")

    -- Sort by "safeGph": Winterspring (90g/h, 45g) > Stratholme (90g/h, 30g) > Dire Maul (10g/h)
    local bySafe = ns2.Tracker.GetLifetimeStats(nil, false, "safeGph")
    eq(bySafe.zones[1].name, "Winterspring", "safeGph sort #1: Winterspring (90g/h)")
    eq(bySafe.zones[2].name, "Stratholme", "safeGph sort #2: Stratholme (90g/h)")
    eq(bySafe.zones[3].name, "Dire Maul", "safeGph sort #3: Dire Maul (10g/h)")

    -- Commit via ResetSession -> zero drift or double-counting on zone elapsed!
    ns2.Tracker.ResetSession(false)
    local afterCommit = ns2.Tracker.GetLifetimeStats(nil, false, "gph")
    eq(afterCommit.zones[1].name, "Dire Maul", "Dire Maul stays #1 after commit")
    eq(afterCommit.zones[1].elapsed, 720, "Dire Maul elapsed preserved identically after commit")
    eq(afterCommit.zones[2].elapsed, 1800, "Winterspring elapsed preserved identically after commit")
    eq(afterCommit.zones[3].elapsed, 1200, "Stratholme elapsed preserved identically after commit")

    -- Stats tab renders cleanly and row tooltips include time, Safe/h vs Total/h*, runs & 5/h cap
    ns2.Window.Show("stats")
    eq(env2.HIVEFarmWindow:IsShown(), true, "stats tab opens")
    local statsPage
    for i = 1, #env2.state.frames do
        local f = env2.state.frames[i]
        if f.sortSeg and f.rows then
            statsPage = f
            break
        end
    end
    assert(statsPage ~= nil, "stats page with sortSeg found")
    -- Switch through sort modes via segmented buttons
    local sortBtns = {}
    for i = 1, #statsPage.sortSeg._children do
        if statsPage.sortSeg._children[i]._kind == "Button" then
            sortBtns[#sortBtns + 1] = statsPage.sortSeg._children[i]
        end
    end
    eq(#sortBtns, 3, "3 sort segmented buttons exist")
    sortBtns[2]:Click("LeftButton") -- GPH
    eq(statsPage.rows[1]._zone.name, "Dire Maul", "UI sortSeg GPH places Dire Maul first")
    sortBtns[3]:Click("LeftButton") -- Safe/h
    eq(statsPage.rows[1]._zone.name, "Winterspring", "UI sortSeg Safe/h places Winterspring first")
    sortBtns[1]:Click("LeftButton") -- Total
    eq(statsPage.rows[1]._zone.name, "Winterspring", "UI sortSeg Total places Winterspring first")
    -- Trigger OnEnter tooltip on Dire Maul row (row 2)
    statsPage.rows[2]._scripts.OnEnter(statsPage.rows[2])
    local tipJoined = table.concat(env2.GameTooltip.lines, "\n")
    assert(tipJoined:find("00:12:00", 1, true), "tooltip shows zone elapsed time")
    assert(tipJoined:find("5/Std.-Cap-Wert", 1, true), "tooltip shows 5/h cap value for instance")
    assert(tipJoined:find("06:00", 1, true), "tooltip shows avg run time")
end)

-- 13. Price hygiene (#3): Trash-BoE protection (saleRate & stale), Enchanter DE vs Non-Enchanter VND, Shift-click override
test("price hygiene (#3): Trash-BoE protection, DE queue safety and persistent Shift-click override", function()
    local slowBoE   = "|cff1eff00|Hitem:20001::::::::60:::::::|h[Schrott-Beinplatten des Wals]|h|r"
    local staleBoE  = "|cff0070dd|Hitem:20002::::::::60:::::::|h[Verstaubte Klinge]|h|r"
    local goodBoE   = "|cff1eff00|Hitem:20003::::::::60:::::::|h[Beliebte Stiefel des Tigers]|h|r"
    local epicBoE   = "|cffa335ee|Hitem:20004::::::::60:::::::|h[Klingenkunst-Handschützer]|h|r"
    local tradeGood = "|cffffffff|Hitem:20005::::::::60:::::::|h[Schwarzer Lotus]|h|r"

    local function setupItems(env)
        env.state.items[20001] = { id = 20001, name = "Schrott-Beinplatten des Wals", link = slowBoE, quality = 2, icon = 134580, sellPrice = 8000, bindType = 2, classID = 4 }
        env.state.items[20002] = { id = 20002, name = "Verstaubte Klinge", link = staleBoE, quality = 3, icon = 135320, sellPrice = 15000, bindType = 2, classID = 2 }
        env.state.items[20003] = { id = 20003, name = "Beliebte Stiefel des Tigers", link = goodBoE, quality = 2, icon = 132535, sellPrice = 7000, bindType = 2, classID = 4 }
        env.state.items[20004] = { id = 20004, name = "Klingenkunst-Handschützer", link = epicBoE, quality = 4, icon = 132950, sellPrice = 20000, bindType = 2, classID = 4 }
        env.state.items[20005] = { id = 20005, name = "Schwarzer Lotus", link = tradeGood, quality = 1, icon = 134206, sellPrice = 1000, bindType = 0, classID = 7 }
    end

    -- A) Non-Enchanter: slow TSM BoE & stale Auctionator BoE both fall back to VND and suppress Big-Drop Toast
    local envN, nsN = boot({ enchanter = false, locale = "deDE" })
    setupItems(envN)
    eq(nsN.db.prices.protectTrashBoE, true, "protectTrashBoE defaults to true")
    assert(type(nsN.db.prices.vendorOverrides) == "table", "vendorOverrides defaults to table")

    envN.TSM_API = {
        ToItemString = function(link)
            local id = link and link:match("item:(%d+)")
            return id and ("i:" .. id) or nil
        end,
        IsCustomPriceValid = function() return true end,
        GetCustomPriceValue = function(src, itemStr)
            if src == "DBMinBuyout" then
                if itemStr == "i:20001" then return 600000 end -- 60g inflated trash BoE!
                if itemStr == "i:20003" then return 250000 end -- 25g liquid BoE
                if itemStr == "i:20004" then return 900000 end -- 90g Epic BoE
                if itemStr == "i:20005" then return 500000 end -- 50g trade good
                return nil
            end
            if src == "DBRegionSaleRate" then
                if itemStr == "i:20001" then return 1 end  -- 0.01 < 0.03 -> trash!
                if itemStr == "i:20003" then return 12 end -- 0.12 >= 0.03 -> liquid!
                if itemStr == "i:20004" then return 1 end  -- 0.01, but Epic -> keep AH!
                if itemStr == "i:20005" then return 1 end  -- 0.01, but Trade Good -> keep AH!
                return nil
            end
            return nil
        end,
    }
    envN.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == staleBoE then return 500000 end -- 50g stale BoE!
                    return nil
                end,
                GetAuctionAgeByItemLink = function(_, l)
                    if l == staleBoE then return 5 end -- 5 days >= staleDays (2) -> stale!
                    return 0
                end,
                GetDisenchantPriceByItemLink = function(_, l)
                    if l == slowBoE then return 25000 end  -- 2.5g DE > 0.8g vendor
                    if l == staleBoE then return 45000 end -- 4.5g DE > 1.5g vendor
                    return nil
                end,
            },
        },
    }
    nsN.db.prices.deductAHCut = false

    -- Verify meta.classID populated (both direct GetItemInfo & GetItemInfoInstant fallback)
    local metaSlow = nsN.Prices.GetItemMeta(slowBoE, 20001)
    eq(metaSlow.classID, 4, "meta.classID captured from GetItemInfo")
    local origGetItemInfo = envN.C_Item.GetItemInfo
    envN.C_Item.GetItemInfo = function(q)
        local n, l, qual, ilvl, req, t, st, sc, el, ico, sp, _, sub, bt = origGetItemInfo(q)
        return n, l, qual, ilvl, req, t, st, sc, el, ico, sp, nil, sub, bt
    end
    local metaFallback = nsN.Prices.GetItemMeta(slowBoE, 20001)
    envN.C_Item.GetItemInfo = origGetItemInfo
    eq(metaFallback.classID, 4, "meta.classID falls back to GetItemInfoInstant when GetItemInfo omits it")

    -- Non-enchanter evaluations
    local v1, s1, ah1 = nsN.Prices.Evaluate(slowBoE, 20001)
    eq(v1, 8000, "slow BoE falls back to vendor for non-enchanter")
    eq(s1, "VND", "slow BoE source is VND for non-enchanter")
    eq(ah1, false, "slow BoE is not AH")

    local v2, s2, ah2 = nsN.Prices.Evaluate(staleBoE, 20002)
    eq(v2, 15000, "stale BoE falls back to vendor for non-enchanter")
    eq(s2, "VND", "stale BoE source is VND for non-enchanter")
    eq(ah2, false, "stale BoE is not AH")

    -- Liquid BoE, Epic BoE & Trade Good MUST keep AH prices!
    local v3, s3, ah3 = nsN.Prices.Evaluate(goodBoE, 20003)
    eq(v3, 250000, "liquid green BoE (saleRate 0.12) keeps AH price")
    eq(s3, "TSM", "liquid green BoE uses TSM")
    eq(ah3, true, "liquid green BoE marked AH")

    local v4, s4 = nsN.Prices.Evaluate(epicBoE, 20004)
    eq(v4, 900000, "Epic BoE protected from trash-BoE downgrade")
    eq(s4, "TSM", "Epic BoE keeps TSM")

    local v5, s5 = nsN.Prices.Evaluate(tradeGood, 20005)
    eq(v5, 500000, "Trade Good protected from trash-BoE downgrade")
    eq(s5, "TSM", "Trade Good keeps TSM")

    -- Looting slow & stale BoEs must NOT fire Big-Drop Toast!
    nsN.Tracker.StartSession()
    nsN.Tracker.AddLootedItem(slowBoE, 20001, 1)
    eq(envN.HIVEFarmDropToast:IsShown(), false, "no inflated big-drop toast for slow trash BoE")
    nsN.Tracker.AddLootedItem(staleBoE, 20002, 1)
    eq(envN.HIVEFarmDropToast:IsShown(), false, "no inflated big-drop toast for stale trash BoE")

    -- Disabling protectTrashBoE restores AH price
    nsN.db.prices.protectTrashBoE = false
    nsN.Prices.InvalidateCache()
    local vOff, sOff, ahOff = nsN.Prices.Evaluate(slowBoE, 20001)
    eq(vOff, 600000, "disabling protectTrashBoE restores TSM AH price")
    eq(sOff, "TSM", "TSM restored when toggle off")
    eq(ahOff, true, "marked AH when toggle off")
    nsN.db.prices.protectTrashBoE = true
    nsN.Prices.InvalidateCache()

    -- B) Enchanter: Trash-BoE falls back to DE value (isAH=false), NO Big-Drop Toast, AND stays in 1-click DE queue!
    local envE, nsE = boot({ enchanter = true, locale = "deDE" })
    setupItems(envE)
    envE.TSM_API = envN.TSM_API
    envE.Auctionator = envN.Auctionator
    nsE.db.prices.deductAHCut = false

    local ev1, es1, eah1 = nsE.Prices.Evaluate(slowBoE, 20001)
    eq(ev1, 25000, "enchanter slow BoE uses DE value (2.5g > 0.8g vendor)")
    eq(es1, "ATR-DE", "enchanter slow BoE source is ATR-DE")
    eq(eah1, false, "enchanter slow BoE fallback is not AH")

    local ev2, es2, eah2 = nsE.Prices.Evaluate(staleBoE, 20002)
    eq(ev2, 45000, "enchanter stale BoE uses DE value (4.5g > 1.5g vendor)")
    eq(es2, "ATR-DE", "enchanter stale BoE source is ATR-DE")
    eq(eah2, false, "enchanter stale BoE fallback is not AH")

    envE.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    nsE.Tracker.StartSession()
    envE.state.bags[0].items[1] = { itemID = 20001, stackCount = 1, hyperlink = slowBoE }
    envE.state.bags[0].items[2] = { itemID = 20002, stackCount = 1, hyperlink = staleBoE }
    nsE.Tracker.AddLootedItem(slowBoE, 20001, 1)
    nsE.Tracker.AddLootedItem(staleBoE, 20002, 1)
    eq(envE.HIVEFarmDropToast:IsShown(), false, "no inflated big-drop toast for enchanter trash BoEs")
    envE.FireEvent("BAG_UPDATE_DELAYED")
    local deQ = nsE.Disenchant.GetQueue()
    eq(#deQ, 2, "both trash BoEs remain in Enchanter 1-click DE queue (not self-excluded!)")
    eq(deQ[1].id, 20002, "higher DE gain stale BoE sorted first")
    eq(deQ[2].id, 20001, "slow BoE sorted second")

    -- C) Persistent Shift-Click Vendor Override + Normal Left-Click Session Override + Persistence across Logout
    nsN.Tracker.AddLootedItem(goodBoE, 20003, 1) -- 25g TSM
    envN.HIVEFarmDropToast.anim:Finish()
    nsN.Window.Show("session")

    -- Find session page lootRows
    local sessPage
    for i = 1, #envN.state.frames do
        local f = envN.state.frames[i]
        if f.lootRows and f.slotRows then sessPage = f; break end
    end
    assert(sessPage ~= nil, "session page found")

    -- Row 1 is goodBoE (highest value 25g)
    eq(sessPage.lootRows[1]._entry.id, 20003, "goodBoE is top loot row")

    -- Normal Left-click -> session-only forcedVendor (NOT permanent override)
    envN.state.shiftDown = false
    sessPage.lootRows[1]:Click("LeftButton")
    eq(nsN.Prices.IsVendorOverride(20003), false, "normal left-click does NOT set permanent override")
    eq(nsN.db.session.items[nsN.Tracker.ItemKey(goodBoE, 20003)].forcedVendor, true, "normal left-click sets session forcedVendor")

    -- Shift+Left-click -> permanent vendor override ON (shows VND* tag & persists in DB)
    envN.state.shiftDown = true
    local targetRow
    for i = 1, #sessPage.lootRows do
        if sessPage.lootRows[i]._entry and sessPage.lootRows[i]._entry.id == 20003 then
            targetRow = sessPage.lootRows[i]
            break
        end
    end
    assert(targetRow ~= nil, "goodBoE row located")
    targetRow:Click("LeftButton")
    eq(nsN.Prices.IsVendorOverride(20003), true, "Shift+click enables permanent vendor override")
    eq(targetRow.src:GetText(), "VND*", "loot row displays VND* tag when permanent override is active")
    targetRow._scripts.OnEnter(targetRow)
    assert(table.concat(envN.GameTooltip.lines, "\n"):find("Dauerhaft auf Händlerpreis", 1, true),
        "loot tooltip shows permanent vendor override notice")

    -- Loot another goodBoE while override is active -> valued at vendor & NO Big-Drop Toast
    nsN.db.hud.dropAlertGold = 1 -- even with 1g threshold, permanent override suppresses toast!
    nsN.Tracker.AddLootedItem(goodBoE, 20003, 1)
    eq(envN.HIVEFarmDropToast:IsShown(), false, "permanent vendor override suppresses Big-Drop Toast")

    -- Persist across logout/login!
    envN.FireEvent("PLAYER_LOGOUT")
    local envP, nsP = boot({ savedDB = envN.HIVEFarmDB, locale = "deDE" })
    setupItems(envP)
    envP.TSM_API = envN.TSM_API
    eq(nsP.Prices.IsVendorOverride(20003), true, "vendor override persists across logout/login")
    local pv, psrc, pAH = nsP.Prices.Evaluate(goodBoE, 20003)
    eq(pv, 7000, "persisted override evaluates at vendor price")
    eq(psrc, "VND", "persisted override source is VND")
    eq(pAH, false, "persisted override is not AH")

    -- Second Shift+Left-click toggles override OFF and clears forcedVendor -> re-prices back to TSM 25g!
    nsP.Tracker.ToggleVendorOverride(nsP.Tracker.ItemKey(goodBoE, 20003), 20003)
    eq(nsP.Prices.IsVendorOverride(20003), false, "second toggle disables permanent override")
    local restored = nsP.db.session.items[nsP.Tracker.ItemKey(goodBoE, 20003)]
    eq(restored.forcedVendor, nil, "disabling override clears session forcedVendor")
    eq(restored.unitValue, 250000, "item re-priced back to 25g TSM after removing override")
    eq(restored.source, "TSM", "item source restored to TSM")

    -- Prices tab opens cleanly with protectTrashBoE toggle
    nsP.Window.Show("prices")
    eq(envP.HIVEFarmWindow:IsShown(), true, "prices tab opens cleanly")
end)

-- 14. First-launch compact single-page tour & default-off HUD
test("first-launch single-page tour, default-off HUD, combat deferral and /hf tour", function()
    -- Fresh install: HUD hidden, single-page tour opens automatically, tourSeen still false
    local env, ns = boot({ locale = "deDE" })
    eq(ns.db.hud.shown, false, "fresh install keeps HUD hidden")
    eq(env.HIVEFarmHUD:IsShown(), false, "HIVEFarmHUD is hidden on fresh login")
    assert(env.HIVEFarmTour ~= nil, "HIVEFarmTour frame created on first login")
    eq(env.HIVEFarmTour:IsShown(), true, "HIVEFarmTour opens automatically on first login")
    eq(ns.db.tourSeen, false, "tourSeen stays false until user finishes or dismisses tour")
    eq(env.HIVEFarmTour.nextBtn, nil, "no multi-page Next button")
    eq(env.HIVEFarmTour.backBtn, nil, "no multi-page Back button")
    eq(env.HIVEFarmTour.skipBtn, nil, "no multi-page Skip button")
    assert(env.HIVEFarmTour.demo ~= nil, "mini-HUD visual example strip built inside tour")
    eq(#env.HIVEFarmTour.rows, 3, "3 compact icon rows built")
    eq(env.HIVEFarmTour.laterBtn:IsShown(), true, "Later visible immediately on single page")
    eq(env.HIVEFarmTour.showHudBtn:IsShown(), true, "Show HUD visible immediately on single page")

    -- Click 'HUD einblenden' -> shows HUD, closes tour, marks tourSeen = true
    env.HIVEFarmTour.showHudBtn:Click()
    eq(ns.db.hud.shown, true, "Show HUD enables db.hud.shown")
    eq(env.HIVEFarmHUD:IsShown(), true, "Show HUD reveals HIVEFarmHUD")
    eq(env.HIVEFarmTour:IsShown(), false, "Show HUD closes HIVEFarmTour")
    eq(ns.db.tourSeen, true, "tourSeen set to true after Show HUD")

    -- Second login with tourSeen == true -> tour does NOT reopen; existing hud.shown == true stays visible
    local savedAfterTour = env.HIVEFarmDB
    local env2, ns2 = boot({ savedDB = savedAfterTour, locale = "enUS" })
    eq(ns2.Tour.IsShown(), false, "tour does not reopen when tourSeen == true")
    eq(ns2.db.hud.shown, true, "saved hud.shown == true preserved on second login")
    eq(env2.HIVEFarmHUD:IsShown(), true, "existing user HUD stays visible")

    -- Existing user without tourSeen (upgraded DB with hud.shown = true) keeps HUD visible and does NOT get a misleading tour popup
    local existingDB = { schema = 2, hud = { shown = true } }
    local envEx, nsEx = boot({ savedDB = existingDB })
    eq(nsEx.db.hud.shown, true, "existing user hud.shown = true untouched by default false")
    eq(nsEx.db.tourSeen, true, "existing install auto-marks tourSeen = true on upgrade")
    eq(nsEx.Tour.IsShown(), false, "existing user with visible HUD does not get first-launch popup")
    eq(envEx.HIVEFarmHUD:IsShown(), true, "existing user HUD remains visible")

    -- Fresh install dismissed via ESC (Hide) marks tourSeen = true without showing HUD
    local envEsc, nsEsc = boot({ locale = "deDE" })
    eq(envEsc.HIVEFarmTour:IsShown(), true, "fresh install opens tour")
    envEsc.HIVEFarmTour:Hide()
    eq(nsEsc.db.tourSeen, true, "ESC / Hide marks tourSeen = true")
    eq(envEsc.HIVEFarmHUD:IsShown(), false, "ESC keeps fresh HUD hidden")

    -- Fresh user clicking 'Later' keeps HUD hidden and marks tourSeen = true
    local envLat, nsLat = boot()
    envLat.HIVEFarmTour.laterBtn:Click()
    eq(nsLat.db.tourSeen, true, "Later marks tourSeen = true")
    eq(nsLat.db.hud.shown, false, "Later keeps HUD hidden")
    eq(envLat.HIVEFarmHUD:IsShown(), false, "HIVEFarmHUD stays hidden after Later")

    -- Login while in combat: tour does NOT pop up during combat, opens cleanly on PLAYER_REGEN_ENABLED
    local envC, nsC = stub.LoadAddon(addonDir, { locale = "deDE" })
    envC.state.combat = true
    envC.FireEvent("ADDON_LOADED", "HIVEFarm")
    envC.FireEvent("PLAYER_LOGIN")
    envC.FireEvent("PLAYER_ENTERING_WORLD")
    eq(nsC.Tour.IsShown(), false, "tour suppressed while logging in during combat")
    eq(nsC.db.tourSeen, false, "tourSeen still false while deferred")

    envC.state.combat = false
    envC.FireEvent("PLAYER_REGEN_ENABLED")
    eq(nsC.Tour.IsShown(), true, "deferred tour opens automatically once combat ends")

    -- /hf tour reopens tour anytime (even after tourSeen == true)
    env2.SlashCmdList.HIVEFARM("tour")
    eq(ns2.Tour.IsShown(), true, "/hf tour reopens tour when tourSeen == true")
    env2.HIVEFarmTour.closeBtn:Click()
    eq(ns2.Tour.IsShown(), false, "close button hides tour")

    -- Window footer 'Quick tour' / 'Kurze Tour' button reopens tour cleanly
    ns2.Window.Show("session")
    assert(env2.HIVEFarmWindow.tourBtn ~= nil, "Window footer tour button exists")
    env2.HIVEFarmWindow.tourBtn:Click()
    eq(ns2.Tour.IsShown(), true, "Window footer button opens tour")
end)

-- 14b. Instance run timer pause/resume, slim 1-/2-row micro bar & Blizzard-icon TRILINEAR crash guard
test("instance run timer pause, slim 2-row micro bar and safe Blizzard icon SetTex", function()
    local env, ns = boot({ now = 1700000000, locale = "deDE" })
    ns.HUD.SetShown(true)
    ns.HUD.SetMode("micro")

    -- World micro bar: narrow 1-row bar (34px tall, <= 260px wide)
    eq(env.HIVEFarmHUD:GetHeight(), 34, "world micro bar is 1 row (34px)")
    assert(env.HIVEFarmHUD:GetWidth() <= 260, "world micro bar stays narrow (" .. tostring(env.HIVEFarmHUD:GetWidth()) .. ")")

    -- Enter Dire Maul, start session, advance 90s -> micro bar switches to compact 2-row layout (56px, narrow!)
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 429
    env.state.instanceName = "Dire Maul"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    ns.Tracker.StartSession()
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.state.now = 1700000090
    ns.HUD.Refresh()
    eq(ns.Tracker.GetRunState().elapsed, 90, "run timer advances to 90s while running")
    eq(ns.Tracker.GetRunState().paused, false, "run timer is not paused while running")
    eq(env.HIVEFarmHUD:GetHeight(), 56, "instance micro bar uses compact 2-row height (56px)")
    assert(env.HIVEFarmHUD:GetWidth() <= 280, "instance micro bar stays narrow (" .. tostring(env.HIVEFarmHUD:GetWidth()) .. ")")

    -- Click Pause -> BOTH session AND instance run timer freeze immediately!
    ns.Tracker.TogglePause()
    eq(ns.Tracker.GetStats().running, false, "session paused")
    eq(ns.Tracker.GetRunState().paused, true, "instance run timer paused with session")
    env.state.now = 1700000390 -- +5 minutes paused
    eq(ns.Tracker.GetStats().elapsed, 90, "session elapsed frozen during pause")
    eq(ns.Tracker.GetRunState().elapsed, 90, "instance run timer frozen during pause")

    -- /reload while paused in instance preserves paused state (does NOT silently unpause!)
    env.FireEvent("PLAYER_LOGOUT")
    local envR, nsR = stub.LoadAddon(addonDir, { now = 1700000450, savedDB = env.HIVEFarmDB, locale = "deDE" })
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.state.instanceID = 429
    envR.state.instanceName = "Dire Maul"
    envR.FireEvent("ADDON_LOADED", "HIVEFarm")
    envR.FireEvent("PLAYER_LOGIN")
    envR.FireEvent("PLAYER_ENTERING_WORLD")
    envR.state.now = 1700000510
    eq(nsR.Tracker.GetRunState().paused, true, "run timer remains paused after /reload")
    eq(nsR.Tracker.GetRunState().elapsed, 90, "paused run timer does not tick after /reload")

    -- Corpse walk while paused stays paused on re-entry until explicitly resumed
    envR.state.deadOrGhost = true
    envR.state.inInstance = false
    envR.state.instanceType = "none"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    envR.state.now = 1700000570
    envR.state.deadOrGhost = false
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    envR.state.now = 1700000630
    eq(nsR.Tracker.GetRunState().paused, true, "corpse re-entry keeps session-paused run paused")
    eq(nsR.Tracker.GetRunState().elapsed, 90, "elapsed still 90s while session remains paused")

    -- Resume -> BOTH session AND run timer continue cleanly from 90s
    nsR.Tracker.TogglePause()
    eq(nsR.Tracker.GetStats().running, true, "session resumed")
    eq(nsR.Tracker.GetRunState().paused, false, "run timer resumed with session")
    envR.state.now = 1700000690 -- +60s active
    eq(nsR.Tracker.GetRunState().elapsed, 150, "run timer resumes cleanly from 90s to 150s")

    -- Auto-pause (AFK) also pauses & resumes active instance run timer
    nsR.db.hud.autoPauseIdle = true
    envR.state.afk = true
    envR.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    envR.state.now = 1700000810 -- +2 min AFK
    eq(nsR.Tracker.GetRunState().paused, true, "AFK auto-pause pauses run timer")
    eq(nsR.Tracker.GetRunState().elapsed, 150, "AFK time excluded from run timer")
    envR.state.afk = false
    envR.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    envR.state.now = 1700000840 -- +30s active
    eq(nsR.Tracker.GetRunState().paused, false, "leaving AFK resumes run timer")
    eq(nsR.Tracker.GetRunState().elapsed, 180, "run timer resumes cleanly after AFK")

    -- Entering a new instance while session is explicitly paused starts the run paused
    nsR.Tracker.PauseSession()
    envR.state.inInstance = false
    envR.state.instanceType = "none"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    envR.state.instanceID = 329
    envR.state.instanceName = "Stratholme"
    envR.state.inInstance = true
    envR.state.instanceType = "party"
    envR.FireEvent("ZONE_CHANGED_NEW_AREA")
    envR.state.now = 1700000900
    eq(nsR.Tracker.GetRunState().paused, true, "new instance entered while paused starts paused")
    eq(nsR.Tracker.GetRunState().elapsed, 0, "new paused run stays at 0s until Start/Resume")

    -- ResetSession(false) returns session to Ready and unpauses active instance run (no frozen PB corruption!)
    nsR.Tracker.ResetSession(false)
    eq(nsR.Tracker.GetRunState().paused, false, "ResetSession(false) unpauses active instance run for Ready state")
    envR.state.now = 1700000945
    eq(nsR.Tracker.GetRunState().elapsed, 45, "unpaused instance run advances cleanly after ResetSession(false)")

    -- Combat click-through disables mouse on micro bar tooltip hit areas too
    envR.FireEvent("PLAYER_REGEN_DISABLED")
    eq(envR.HIVEFarmHUD:IsMouseEnabled(), false, "micro HUD root click-through in combat")
    envR.FireEvent("PLAYER_REGEN_ENABLED")
    eq(envR.HIVEFarmHUD:IsMouseEnabled(), true, "micro HUD root mouse restored after combat")

    -- Media.SetTex crash guard: TRILINEAR ONLY for HIVEFarm's own TGA assets, NEVER for Blizzard FileData IDs or Interface\Icons\
    local calls = {}
    local probe = envR.CreateFrame("Frame", nil, envR.UIParent):CreateTexture()
    local origSet = probe.SetTexture
    probe.SetTexture = function(self, path, wrapH, wrapV, filter)
        calls[#calls + 1] = { path = path, wrapH = wrapH, wrapV = wrapV, filter = filter }
        return origSet(self, path)
    end
    nsR.Media.SetIcon(probe, "gear")
    nsR.Media.SetTex(probe, 132789)
    nsR.Media.SetTex(probe, "Interface\\Icons\\Spell_Fire_Fire")
    eq(calls[1].filter, "TRILINEAR", "addon TGA icon uses TRILINEAR")
    eq(calls[1].wrapH, nil, "addon TGA icon passes nil wrapH (matches WoW 1.60.1 convention)")
    eq(calls[2].path, 132789, "numeric Blizzard FileData ID passed through")
    eq(calls[2].filter, nil, "numeric Blizzard FileData ID NEVER passes TRILINEAR")
    eq(calls[3].path, "Interface\\Icons\\Spell_Fire_Fire", "Blizzard Interface\\Icons path passed through")
    eq(calls[3].filter, nil, "Blizzard Interface\\Icons path NEVER passes TRILINEAR")

    -- Disenchant button: useOnKeyDown=false (Forever 16001 ActionButtonUseKeyDown fix), real WoW spell icon, visible in Micro mode too
    local envD, nsD = boot({ now = 1700000000, locale = "deDE", enchanter = true })
    nsD.HUD.SetShown(true)
    nsD.db.hud.showLootTicker = true
    nsD.db.hud.goldGoal = 50
    eq(envD.HIVEFarmHUDDisenchantBtn:GetAttribute("useOnKeyDown"), false, "DE SecureActionButton sets useOnKeyDown=false")
    assert(tostring(envD.HIVEFarmHUDDisenchantBtn.ico._texture):find("INV_Enchant_Disenchant", 1, true), "DE button uses original WoW Disenchant icon")

    envD.state.inInstance = true
    envD.state.instanceType = "party"
    envD.state.instanceID = 209
    envD.state.instanceName = "Zul'Farrak"
    envD.FireEvent("ZONE_CHANGED_NEW_AREA")
    nsD.Tracker.StartSession()
    local vestLink = "|cff0070dd|Hitem:9476::::::::60:::::::|h[Opferkettenweste]|h|r"
    envD.state.items[9476] = { id = 9476, name = "Opferkettenweste", link = vestLink, quality = 3, icon = 132624, sellPrice = 10000, bindType = 2, classID = 4 }
    envD.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemLink = function() return 10000 end,
        GetDisenchantPriceByItemLink = function() return 50000 end,
    } } }
    envD.state.bags[0] = { slots = 16, bagType = 0, items = { [1] = { itemID = 9476, stackCount = 1, hyperlink = vestLink } } }
    envD.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 25 Gold.")
    envD.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. vestLink .. ".")
    envD.FireEvent("BAG_UPDATE_DELAYED")
    nsD.HUD.Refresh()

    -- Compact tile: inline Gold Goal bar (clickable to edit live), real Zul'Farrak icon on run row & mouseover tooltip on loot row
    local compactBox, microBox
    for i = 1, #envD.state.frames do
        local f = envD.state.frames[i]
        if f.goalRow and f.lootRows and f.runIco then compactBox = f end
        if f.row1 and f.row2 and f.deSlot then microBox = f end
    end
    assert(compactBox ~= nil and microBox ~= nil, "compactBox and microBox found")
    eq(compactBox.goalRow:IsShown(), true, "inline Gold Goal row visible in compact tile")
    assert(compactBox.goalTxt:GetText():find("/ 50g", 1, true), "inline Gold Goal shows X / 50g")
    compactBox.goalRow:Click()
    eq(compactBox.goalEdit:IsShown(), true, "clicking Gold Goal row opens inline editor")
    compactBox.goalEdit:SetText("200")
    compactBox.goalEdit._scripts.OnEnterPressed(compactBox.goalEdit)
    eq(nsD.db.hud.goldGoal, 200, "inline Gold Goal editor updates goldGoal live to 200g")
    eq(compactBox.goalEdit:IsShown(), false, "inline Gold Goal editor closes after Enter")
    assert(compactBox.goalTxt:GetText():find("/ 200g", 1, true), "inline Gold Goal readout updates to / 200g")
    nsD.db.hud.goldGoal = 50
    nsD.HUD.Refresh()
    eq(compactBox.runIco._texture, "Interface\\Icons\\INV_Misc_Head_Troll_01", "compact run row uses real Zul'Farrak icon")
    eq(compactBox.lootRows[1]:IsMouseEnabled(), true, "HUD loot row accepts mouseover")
    local sawLink = nil
    envD.GameTooltip.SetHyperlink = function(_, lnk) sawLink = lnk end
    compactBox.lootRows[1]._scripts.OnEnter(compactBox.lootRows[1])
    eq(sawLink, vestLink, "HUD loot row mouseover displays item hyperlink tooltip")
    envD.FireEvent("PLAYER_REGEN_DISABLED")
    eq(compactBox.lootRows[1]:IsMouseEnabled(), false, "HUD loot row click-through in combat")
    eq(compactBox.goalRow:IsMouseEnabled(), false, "Gold Goal row click-through in combat")
    envD.FireEvent("PLAYER_REGEN_ENABLED")
    eq(compactBox.lootRows[1]:IsMouseEnabled(), true, "HUD loot row mouseover restored after combat")

    -- Micro mode: DE button visible (incl. label through first-frame nil GetLeft retry), Zul'Farrak icon on row 2, and clickable Gold Goal progress
    nsD.HUD.SetMode("micro")
    nsD.HUD.Refresh()
    eq(microBox.deSlot:IsShown(), true, "micro bar shows context DE action slot")
    eq(envD.HIVEFarmHUDDisenchantBtn:IsShown(), true, "DE overlay armed and shown in micro mode")
    assert(envD.HIVEFarmHUDDisenchantBtn.label:GetText():find("Entzaubern %(1%)", 1), "DE overlay has formatted label")
    -- Simulate first-frame nil GetLeft -> C_Timer.After(0) retry preserves DE label
    local origGetLeft = microBox.deSlot.GetLeft
    microBox.deSlot.GetLeft = function() return nil end
    envD.HIVEFarmHUDDisenchantBtn:SetLabelText("")
    nsD.HUD.Refresh()
    eq(envD.HIVEFarmHUDDisenchantBtn:IsShown(), false, "DE overlay defers when slot bounds unresolved")
    microBox.deSlot.GetLeft = origGetLeft
    local retryTimer = envD.state.timers[#envD.state.timers]
    assert(retryTimer ~= nil and retryTimer.delay == 0, "first-frame 0s retry scheduled")
    retryTimer.cb()
    eq(envD.HIVEFarmHUDDisenchantBtn:IsShown(), true, "DE overlay shown after 0s retry")
    assert(envD.HIVEFarmHUDDisenchantBtn.label:GetText():find("Entzaubern %(1%)", 1), "DE label preserved across 0s retry")
    eq(microBox.runIco._texture, "Interface\\Icons\\INV_Misc_Head_Troll_01", "micro run row uses real Zul'Farrak icon")
    eq(microBox.total:GetText(), "26g/50g", "micro bar shows compact whole-gold goal progress 26g/50g")
    assert(microBox.goalEdit:GetFrameLevel() > microBox.gphHit:GetFrameLevel(), "micro goalEdit sits above gphHit")
    -- Opening micro goalEdit with showSessionTotal == false still widens bar enough for 66px edit box
    nsD.db.hud.showSessionTotal = false
    nsD.HUD.Refresh()
    microBox.gphHit:Click()
    eq(microBox.goalEdit:IsShown(), true, "clicking micro Gold Goal opens inline editor")
    assert(envD.HIVEFarmHUD:GetWidth() >= 248, "micro bar reserves width for inline goal editor")
    microBox.goalEdit:SetText("120")
    microBox.goalEdit._scripts.OnEnterPressed(microBox.goalEdit)
    eq(nsD.db.hud.goldGoal, 120, "micro inline editor updates goldGoal to 120g")
    nsD.db.hud.showSessionTotal = true
    nsD.HUD.Refresh()
    eq(microBox.total:GetText(), "26g/120g", "micro bar updates readout to 26g/120g")
end)


-- 15. #5 Forever 5/h Cap-Pacing tooltip & account-wide "Slot frei!" notification
test("Forever 5/h cap-pacing tooltip and account-wide slot-freed notification", function()
    local env, ns = boot({ now = 1700000000, locale = "deDE" })
    ns.HUD.SetShown(true)
    local freedEvents = {}
    ns.On("LOCKOUT_SLOT_FREED", function(count, cap)
        freedEvents[#freedEvents + 1] = { count = count, cap = cap }
    end)

    -- Burn 5 slots -> lockoutWasCapped becomes true and exactly ONE C_Timer.After is armed
    local t0 = env.state.now
    for i = 1, 5 do
        env.state.now = t0 + (i - 1) * 60
        ns.Lockouts.RecordSlot("Dire Maul", 429, env.state.now)
    end
    eq(ns.db.lockoutWasCapped, true, "lockoutWasCapped set at 5/5")
    eq(#env.state.timers, 1, "exactly one C_Timer.After armed at 5/5")
    eq(env.state.timers[1].delay, 3361, "timer delay matches nextFreeIn + 1")

    -- Repeated GetSlots/Prune/OnZoneCheck while still capped must NOT arm duplicate timers
    ns.Lockouts.GetSlots()
    ns.Lockouts.Prune()
    ns.Lockouts.OnZoneCheck()
    eq(#env.state.timers, 1, "no duplicate timer armed while capped on same oldest slot")

    -- Advance past 1h from oldest slot and fire timer -> fires LOCKOUT_SLOT_FREED ONCE + chat + notice toast
    env.state.now = t0 + 3601
    env.state.timers[1].cb()
    eq(#freedEvents, 1, "LOCKOUT_SLOT_FREED emitted once")
    eq(freedEvents[1].count, 4, "count is 4 after oldest expires")
    eq(freedEvents[1].cap, 5, "cap is 5")
    eq(ns.db.lockoutWasCapped, false, "lockoutWasCapped cleared immediately")
    eq(env.HIVEFarmDropToast:IsShown(), true, "notice toast shown on slot freed")
    eq(env.HIVEFarmDropToast.val:GetText(), "4/5", "toast shows 4/5")
    local sawChat = false
    for i = 1, #env.state.chat do
        if env.state.chat[i]:find("Instanz-Slot frei (4/5)", 1, true) then sawChat = true end
    end
    assert(sawChat, "calm chat line printed for slot freed")
    env.HIVEFarmDropToast.anim:Finish()

    -- Re-firing timer or CheckSlotFreed does not fire again
    env.state.timers[1].cb()
    ns.Lockouts.CheckSlotFreed()
    eq(#freedEvents, 1, "slot freed never double-fires")

    -- Generation token discards stale timer after ClearAll()
    ns.Lockouts.RecordSlot("Dire Maul", 429, env.state.now)
    eq(ns.db.lockoutWasCapped, true, "capped again at 5/5")
    eq(#env.state.timers, 2, "new timer armed for new oldest slot")
    local staleTimer = env.state.timers[2]
    ns.Lockouts.ClearAll()
    env.state.now = env.state.now + 4000
    staleTimer.cb()
    eq(#freedEvents, 1, "stale timer discarded via generation token after ClearAll")

    -- Account-wide twink notification on login after 1h
    local tTwink = env.state.now
    for i = 1, 5 do
        env.state.now = tTwink + (i - 1) * 30
        ns.Lockouts.RecordSlot("Stratholme", 329, env.state.now)
    end
    local sharedDB = env.HIVEFarmDB
    local envTwink, nsTwink = boot({ now = tTwink + 3605, charName = "TwinkDruid", savedDB = sharedDB })
    eq(nsTwink.db.lockoutWasCapped, false, "twink clears lockoutWasCapped on login")
    eq(envTwink.HIVEFarmDropToast:IsShown(), true, "twink sees account-wide slot-freed notice toast on login")
    eq(envTwink.HIVEFarmDropToast.val:GetText(), "4/5", "twink toast shows 4/5")
    envTwink.HIVEFarmDropToast.anim:Finish()

    -- 12-Min Cap-Pacing tooltip on runBlock (appears from 3/5 onward) + combat mouse guard
    local envP, nsP = boot({ now = 1700010000, locale = "deDE" })
    envP.state.inInstance = true
    envP.state.instanceType = "party"
    envP.state.instanceID = 429
    envP.state.instanceName = "Düsterbruch"
    envP.FireEvent("ZONE_CHANGED_NEW_AREA")
    envP.FireEvent("PLAYER_REGEN_DISABLED") -- 1/5
    envP.state.now = 1700010300 -- 5:00 in run
    nsP.HUD.Refresh()

    -- Find compactBox runBlock & gphBlock from HUD children
    local compactBox = envP.HIVEFarmHUD._children[1]
    assert(compactBox and compactBox.runBlock and compactBox.gphBlock, "compact HUD blocks exist")
    compactBox.runBlock._scripts.OnEnter(compactBox.runBlock)
    local hasPacingAt1 = false
    for i = 1, #envP.GameTooltip.lines do
        if envP.GameTooltip.lines[i]:find("12:00", 1, true) then hasPacingAt1 = true end
    end
    eq(hasPacingAt1, false, "no 12-min pacing warning at 1/5")

    nsP.Lockouts.RecordSlot("Düsterbruch", 429, envP.state.now - 120) -- 2/5
    nsP.Lockouts.RecordSlot("Düsterbruch", 429, envP.state.now - 60)  -- 3/5
    compactBox.runBlock._scripts.OnEnter(compactBox.runBlock)
    local hasPacingAt3, hasSlotsAt3 = false, false
    for i = 1, #envP.GameTooltip.lines do
        local line = envP.GameTooltip.lines[i]
        if line:find("12:00", 1, true) then hasPacingAt3 = true end
        if line:find("3/5", 1, true) then hasSlotsAt3 = true end
    end
    assert(hasPacingAt3, "12-min cap-pacing hint shown from 3/5 onward")
    assert(hasSlotsAt3, "pacing tooltip shows current 3/5 slot count")

    -- Combat click-through disables mouse on runBlock & gphBlock too
    envP.state.combat = true
    envP.FireEvent("PLAYER_REGEN_DISABLED")
    eq(compactBox.runBlock:IsMouseEnabled(), false, "runBlock respects combat click-through")
    eq(compactBox.gphBlock:IsMouseEnabled(), false, "gphBlock respects combat click-through")
    envP.state.combat = false
    envP.FireEvent("PLAYER_REGEN_ENABLED")
    eq(compactBox.runBlock:IsMouseEnabled(), true, "runBlock mouse restored out of combat")
    eq(compactBox.gphBlock:IsMouseEnabled(), true, "gphBlock mouse restored out of combat")
end)

-- 16. #7 Gentle Auto-Pause on AFK / Resting city, Secret-Value guard, manual pause preservation & loot auto-resume
test("auto-pause on AFK/resting with Secret-Value guard, manual pause safety and loot auto-resume", function()
    local env, ns = boot({ now = 1700020000, locale = "deDE" })
    ns.HUD.SetShown(true)
    eq(ns.db.hud.autoPauseIdle, false, "autoPauseIdle defaults to false")

    local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Rechtschaffene Kugel]|h|r"
    env.state.items[12811] = { name = "Rechtschaffene Kugel", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0 }

    ns.Tracker.StartSession()
    -- Disabled by default: AFK/resting does NOT pause
    env.state.afk = true
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    eq(ns.Tracker.GetStats().running, true, "AFK does not pause when autoPauseIdle is off")
    env.state.afk = false

    -- Enable autoPauseIdle
    ns.db.hud.autoPauseIdle = true

    -- Forever 16001 Secret-Value guard on UnitIsAFK & IsResting: must NEVER error or falsely pause!
    local secretFlag = {}
    env.state.secretValues[secretFlag] = true
    env.state.afk = secretFlag
    env.state.resting = secretFlag
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    env.FireEvent("PLAYER_UPDATE_RESTING")
    eq(ns.Tracker.GetStats().running, true, "secret value from UnitIsAFK/IsResting safely ignored")
    eq(ns.Tracker.GetStats().autoPauseReason, nil, "no autoPauseReason from secret value")
    env.state.afk = false
    env.state.resting = false

    -- Non-player unit flag change ignored
    env.state.afk = true
    env.FireEvent("PLAYER_FLAGS_CHANGED", "party1")
    eq(ns.Tracker.GetStats().running, true, "party1 PLAYER_FLAGS_CHANGED ignored")

    -- Player AFK auto-pauses with reason "afk" and HUD displays Pausiert (AFK)
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    local st = ns.Tracker.GetStats()
    eq(st.running, false, "AFK auto-pauses running session")
    eq(st.autoPauseReason, "afk", "autoPauseReason is afk")
    local compactBox = env.HIVEFarmHUD._children[1]
    assert(compactBox.clock:GetText():find("Pausiert (AFK)", 1, true), "HUD shows Pausiert (AFK)")

    -- Leaving AFK auto-resumes
    env.state.afk = false
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    st = ns.Tracker.GetStats()
    eq(st.running, true, "leaving AFK auto-resumes")
    eq(st.autoPauseReason, nil, "autoPauseReason cleared on resume")

    -- Entering resting city auto-pauses with reason "resting" and HUD displays Pausiert (Stadt)
    env.state.resting = true
    env.FireEvent("PLAYER_UPDATE_RESTING")
    st = ns.Tracker.GetStats()
    eq(st.running, false, "resting city auto-pauses running session")
    eq(st.autoPauseReason, "resting", "autoPauseReason is resting")
    assert(compactBox.clock:GetText():find("Pausiert (Stadt)", 1, true), "HUD shows Pausiert (Stadt)")

    -- While still resting in a city, opening clams or disenchanting (CHAT_MSG_LOOT) MUST keep session paused!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Gegenstand: " .. orbLink .. ".")
    eq(ns.Tracker.GetStats().running, false, "pushed item does not auto-resume")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    eq(ns.Tracker.GetStats().running, false, "loot while still resting in city (e.g. clam/DE) stays paused")
    eq(ns.Tracker.GetStats().autoPauseReason, "resting", "still auto-paused for resting")
    eq(ns.Tracker.GetStats().itemCopper, 0, "city clam/DE loot does not corrupt paused session")

    -- Once back outside the city (resting == false, even before PLAYER_UPDATE_RESTING fires), genuine mob loot auto-resumes!
    env.state.resting = false
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Gegenstand: " .. orbLink .. ".")
    eq(ns.Tracker.GetStats().running, false, "pushed item still does not auto-resume")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    st = ns.Tracker.GetStats()
    eq(st.running, true, "first genuine mob loot outside city auto-resumes")
    eq(st.autoPauseReason, nil, "autoPauseReason cleared on loot auto-resume")
    eq(st.itemCopper, 10000, "resuming loot counted immediately")

    -- While still AFK, stray loot keeps session paused; once AFK clears (even before event), CHAT_MSG_MONEY auto-resumes
    env.state.afk = true
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    eq(ns.Tracker.GetStats().running, false, "AFK paused again")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    eq(ns.Tracker.GetStats().running, false, "loot while still AFK stays paused")
    env.state.afk = false
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 2 Gold.")
    eq(ns.Tracker.GetStats().running, true, "money loot after AFK clears auto-resumes")
    eq(ns.Tracker.GetStats().rawCopper, 20000, "resuming money loot counted immediately")

    -- Manual pause MUST NEVER auto-resume on leaving AFK/city or on loot/money!
    ns.Tracker.PauseSession()
    eq(ns.Tracker.GetStats().running, false, "manually paused")
    eq(ns.Tracker.GetStats().autoPauseReason, nil, "manual pause has nil autoPauseReason")
    env.state.afk = true
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    env.state.afk = false
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    env.state.resting = true
    env.FireEvent("PLAYER_UPDATE_RESTING")
    env.state.resting = false
    env.FireEvent("PLAYER_UPDATE_RESTING")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
    st = ns.Tracker.GetStats()
    eq(st.running, false, "manually paused session NEVER auto-resumes")
    -- Disabling autoPauseIdle while currently auto-paused clears autoPauseReason immediately & blocks loot auto-resume!
    ns.Tracker.StartSession()
    env.state.resting = true
    env.FireEvent("PLAYER_UPDATE_RESTING")
    eq(ns.Tracker.GetStats().running, false, "auto-paused in city again")
    eq(ns.Tracker.GetStats().autoPauseReason, "resting", "autoPauseReason set to resting")
    assert(compactBox.clock:GetText():find("Pausiert (Stadt)", 1, true), "HUD shows Pausiert (Stadt) before disabling option")
    ns.db.hud.autoPauseIdle = false
    ns.Tracker.CheckIdleAutoPause()
    st = ns.Tracker.GetStats()
    eq(st.running, false, "remains paused after disabling autoPauseIdle")
    eq(st.autoPauseReason, nil, "autoPauseReason cleared when disabling autoPauseIdle")
    assert(not compactBox.clock:GetText():find("Stadt", 1, true), "HUD no longer shows Pausiert (Stadt)")
    assert(compactBox.clock:GetText():find("Pausiert", 1, true), "HUD falls back to plain Pausiert")
    env.state.resting = false
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. orbLink .. ".")
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 3 Gold.")
    eq(ns.Tracker.GetStats().running, false, "loot/money do NOT auto-resume when autoPauseIdle is disabled")
    eq(ns.Tracker.GetStats().itemCopper, 10000, "loot ignored while autoPauseIdle disabled")
    eq(ns.Tracker.GetStats().rawCopper, 20000, "money ignored while autoPauseIdle disabled")
end)

-- 17. #8 Consumable cost deduction (incl. quiver, conjured ignored, UI/grace ignored) & 2px gold goal bar + one-shot toast
test("consumable cost deduction and 2px gold goal bar with one-shot toast", function()
    local env, ns = boot({ now = 1700030000, locale = "deDE" })
    ns.HUD.SetShown(true)
    eq(ns.db.prices.deductConsumables, false, "deductConsumables defaults to false")
    eq(ns.db.hud.goldGoal, 0, "goldGoal defaults to 0")

    local potLink   = "|cffffffff|Hitem:13444::::::::60:::::::|h[Erheblicher Manatrank]|h|r"
    local arrowLink = "|cffffffff|Hitem:18042::::::::60:::::::|h[Thoriumpfeil]|h|r"
    local runeLink  = "|cffffffff|Hitem:17031::::::::60:::::::|h[Rune der Teleportation]|h|r"
    local waterLink = "|cffffffff|Hitem:8079::::::::60:::::::|h[Herbeigezaubertes Kristallwasser]|h|r"
    local breadLink = "|cffffffff|Hitem:8076::::::::60:::::::|h[Herbeigezaubertes Süßbrot]|h|r"

    env.state.items[13444] = { id = 13444, name = "Erheblicher Manatrank", link = potLink, quality = 1, icon = 134856, sellPrice = 500, bindType = 0, classID = 0 }
    env.state.items[18042] = { id = 18042, name = "Thoriumpfeil", link = arrowLink, quality = 1, icon = 132384, sellPrice = 50, bindType = 0, classID = 6 }
    env.state.items[17031] = { id = 17031, name = "Rune der Teleportation", link = runeLink, quality = 1, icon = 134419, sellPrice = 1000, bindType = 0, classID = 5 }
    env.state.items[8079]  = { id = 8079, name = "Herbeigezaubertes Kristallwasser", link = waterLink, quality = 1, icon = 132805, sellPrice = 0, bindType = 1, classID = 0 }
    env.state.items[8076]  = { id = 8076, name = "Herbeigezaubertes Süßbrot", link = breadLink, quality = 1, icon = 133951, sellPrice = 0, bindType = 0, classID = 0 }

    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == potLink then return 20000 end -- 2g
                    if l == waterLink then return 99999 end -- conjured BoP with 0 sellPrice MUST still be ignored!
                    return nil
                end,
            },
        },
    }
    ns.db.prices.deductAHCut = false
    ns.db.prices.deductConsumables = true

    -- Bag 0 (regular) + Bag 1 (Quiver, bagType = 1!)
    env.state.bags[0] = {
        slots = 16,
        bagType = 0,
        items = {
            [1] = { itemID = 13444, stackCount = 10, hyperlink = potLink },
            [2] = { itemID = 17031, stackCount = 5, hyperlink = runeLink },
            [3] = { itemID = 8079, stackCount = 20, hyperlink = waterLink, isBound = true },
            [4] = { itemID = 8076, stackCount = 20, hyperlink = breadLink },
        },
    }
    env.state.bags[1] = {
        slots = 18,
        bagType = 1, -- Quiver!
        items = {
            [1] = { itemID = 18042, stackCount = 200, hyperlink = arrowLink },
        },
    }

    ns.Tracker.StartSession()
    env.state.now = env.state.now + 300 -- 5 min
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 60 Gold.")

    -- Use 1 mana potion (2g), 1 rune (10s), 10 quiver arrows (5s), 3 conjured water (ignored), 2 conjured bread (ignored)
    env.state.bags[0].items[1].stackCount = 9
    env.state.bags[0].items[2].stackCount = 4
    env.state.bags[0].items[3].stackCount = 17
    env.state.bags[0].items[4].stackCount = 18
    env.state.bags[1].items[1].stackCount = 190
    env.FireEvent("BAG_UPDATE_DELAYED")

    local st = ns.Tracker.GetStats()
    eq(st.consumableCopper, 21500, "potion + rune + quiver arrows counted; conjured water/bread ignored")
    eq(st.net, 600000 - 21500, "consumables deducted from session net")
    local lt = ns.Tracker.GetLifetimeStats()
    eq(lt.consumableCopper, 21500, "consumables included in lifetime stats")
    eq(lt.total, 600000 - 21500, "consumables deducted from lifetime total")

    -- Bank / Merchant + 1.5s grace period must NEVER count as consumption!
    env.FireEvent("BANKFRAME_OPENED")
    env.state.bags[0].items[1].stackCount = 4 -- deposited 5 potions in bank
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("BANKFRAME_CLOSED")
    env.state.bags[0].items[1].stackCount = 3 -- delayed bag update within 1.5s grace
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(ns.Tracker.GetStats().consumableCopper, 21500, "bank deposit and post-close grace ignored")

    -- After grace period expires, drinking another potion counts cleanly
    env.state.now = env.state.now + 3
    env.state.bags[0].items[1].stackCount = 2
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(ns.Tracker.GetStats().consumableCopper, 41500, "potion consumed after grace period counted")

    -- 2px Gold Goal bar via Window EditBox + Tooltip + one-shot toast
    local compactBox = env.HIVEFarmHUD._children[1]
    eq(compactBox.accentFill:IsShown(), false, "accentFill hidden when goldGoal == 0")

    ns.Window.Show("session")
    local eb = env.HIVEFarmGoldGoalInput
    assert(eb, "gold goal EditBox created in Session tab")
    eb:SetFocus()
    eb:SetText("100")
    eb._scripts.OnEnterPressed(eb)
    eq(ns.db.hud.goldGoal, 100, "goldGoal updated to 100g via EditBox")
    eq(compactBox.accentFill:IsShown(), true, "2px accentFill shown for active gold goal")
    assert(compactBox.accentFill:GetWidth() > 100 and compactBox.accentFill:GetWidth() < 284, "accentFill width reflects ~56% progress")
    eq(ns.db.session.goalAlerted, false, "goalAlerted still false below 100%")

    -- Hover gphBlock -> shows Repair/Consumable breakdown + Gold goal progress & ETA
    compactBox.gphBlock._scripts.OnEnter(compactBox.gphBlock)
    local sawCosts, sawGoal, sawEta = false, false, false
    for i = 1, #env.GameTooltip.lines do
        local l = env.GameTooltip.lines[i]
        if l:find("Verbrauch", 1, true) then sawCosts = true end
        if l:find("100g", 1, true) then sawGoal = true end
        if l:find("Noch ca.", 1, true) then sawEta = true end
    end
    assert(sawCosts, "gphBlock tooltip shows Repair/Consumable breakdown")
    assert(sawGoal, "gphBlock tooltip shows gold goal progress")
    assert(sawEta, "gphBlock tooltip shows ETA")

    -- Reach 100g net -> one-shot toast + emerald 100% bar
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 50 Gold.")
    eq(ns.db.session.goalAlerted, true, "goalAlerted set at 100%")
    eq(env.HIVEFarmDropToast:IsShown(), true, "gold goal notice toast shown at 100%")
    eq(env.HIVEFarmDropToast.val:GetText(), "100g", "toast shows 100g goal")
    eq(compactBox.accentFill:GetWidth(), 284, "accentFill spans full 284px track at 100%")
    env.HIVEFarmDropToast.anim:Finish()

    -- More loot past 100g does NOT re-trigger toast
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
    eq(env.HIVEFarmDropToast:IsShown(), false, "gold goal toast fires only once per session")

    -- Increasing goal to 200g resets goalAlerted and fires once again when 200g is reached
    eb:SetFocus()
    eb:SetText("200")
    eb._scripts.OnEnterPressed(eb)
    eq(ns.db.hud.goldGoal, 200, "goal raised to 200g")
    eq(ns.db.session.goalAlerted, false, "goalAlerted reset when goal increased")
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 90 Gold.")
    eq(ns.db.session.goalAlerted, true, "goalAlerted set for 200g")
    eq(env.HIVEFarmDropToast:IsShown(), true, "toast fires once for raised 200g goal")
    eq(env.HIVEFarmDropToast.val:GetText(), "200g", "toast shows 200g goal")
    env.HIVEFarmDropToast.anim:Finish()

    -- Resetting goal to 0 restores classic HIVE red accent and hides accentFill
    eb:SetFocus()
    eb:SetText("0")
    eb._scripts.OnEnterPressed(eb)
    eq(ns.db.hud.goldGoal, 0, "goldGoal turned off with 0")
    eq(compactBox.accentFill:IsShown(), false, "accentFill hidden when goal turned off")
end)

-- 18. Smart Merchant Sell (#1): rules, baseline/stack protection, vendorOverrides, DE/Epic/Quest guards, 12-item cap
test("Smart Merchant Sell rules, protections, vendorOverrides and 12-slot buyback cap", function()
    local env, ns = boot({ enchanter = true, locale = "deDE" })
    eq(env.HIVEFarmMerchantSellBtn, nil, "merchant button not created before MERCHANT_SHOW (load-time silence)")

    local grayLink     = "|cff9d9d9d|Hitem:20001::::::::60:::::::|h[Zerbrochene Klaue]|h|r"
    local grayQuest    = "|cff9d9d9d|Hitem:20002::::::::60:::::::|h[Grauer Quest-Rest]|h|r"
    local vndLink      = "|cffffffff|Hitem:20003::::::::60:::::::|h[Abgenutzte Stiefel]|h|r"
    local tradeVndLink = "|cffffffff|Hitem:20011::::::::60:::::::|h[Runenstoff]|h|r"
    local forcedLink   = "|cffffffff|Hitem:20004::::::::60:::::::|h[Schweres Leder]|h|r"
    local overrideLink = "|cffffffff|Hitem:20005::::::::60:::::::|h[Override-Kraut]|h|r"
    local ahLink       = "|cffffffff|Hitem:20006::::::::60:::::::|h[Schwarzer Lotus]|h|r"
    local deLink       = "|cff1eff00|Hitem:20007::::::::60:::::::|h[Grüne Armschienen]|h|r"
    local epicLink     = "|cffa335ee|Hitem:20008::::::::60:::::::|h[Epischer Ring]|h|r"
    local questLink    = "|cffffffff|Hitem:20009::::::::60:::::::|h[Brief des Kommandanten]|h|r"
    local zeroLink     = "|cff9d9d9d|Hitem:20010::::::::60:::::::|h[Wertloser Stein]|h|r"
    local staleBlueBoE = "|cff0070dd|Hitem:20012::::::::60:::::::|h[Blaue BoE-Klinge]|h|r"
    local staleGrnBoE  = "|cff1eff00|Hitem:20013::::::::60:::::::|h[Grüne Stale-Handschuhe]|h|r"

    env.state.items[20001] = { id = 20001, name = "Zerbrochene Klaue", link = grayLink, quality = 0, icon = 134100, sellPrice = 2000, bindType = 0, classID = 15 }
    env.state.items[20002] = { id = 20002, name = "Grauer Quest-Rest", link = grayQuest, quality = 0, icon = 134100, sellPrice = 2000, bindType = 0, classID = 12 }
    env.state.items[20003] = { id = 20003, name = "Abgenutzte Stiefel", link = vndLink, quality = 1, icon = 132535, sellPrice = 3000, bindType = 0, classID = 4 }
    env.state.items[20011] = { id = 20011, name = "Runenstoff", link = tradeVndLink, quality = 1, icon = 132903, sellPrice = 400, bindType = 0, classID = 7 }
    env.state.items[20004] = { id = 20004, name = "Schweres Leder", link = forcedLink, quality = 1, icon = 134250, sellPrice = 4000, bindType = 0, classID = 7 }
    env.state.items[20005] = { id = 20005, name = "Override-Kraut", link = overrideLink, quality = 1, icon = 134200, sellPrice = 5000, bindType = 0, classID = 7 }
    env.state.items[20006] = { id = 20006, name = "Schwarzer Lotus", link = ahLink, quality = 1, icon = 134220, sellPrice = 1000, bindType = 0, classID = 7 }
    env.state.items[20007] = { id = 20007, name = "Grüne Armschienen", link = deLink, quality = 2, icon = 132600, sellPrice = 6000, bindType = 1, classID = 4 }
    env.state.items[20008] = { id = 20008, name = "Epischer Ring", link = epicLink, quality = 4, icon = 133345, sellPrice = 15000, bindType = 1, classID = 4 }
    env.state.items[20009] = { id = 20009, name = "Brief des Kommandanten", link = questLink, quality = 1, icon = 134327, sellPrice = 500, bindType = 4, classID = 7 }
    env.state.items[20010] = { id = 20010, name = "Wertloser Stein", link = zeroLink, quality = 0, icon = 134100, sellPrice = 0, bindType = 0, classID = 15 }
    env.state.items[20012] = { id = 20012, name = "Blaue BoE-Klinge", link = staleBlueBoE, quality = 3, icon = 135320, sellPrice = 30000, bindType = 2, classID = 2 }
    env.state.items[20013] = { id = 20013, name = "Grüne Stale-Handschuhe", link = staleGrnBoE, quality = 2, icon = 132950, sellPrice = 8000, bindType = 2, classID = 4 }

    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == forcedLink or l == overrideLink then return 10000 end
                    if l == ahLink then return 900000 end
                    if l == staleBlueBoE then return 800000 end -- 80g blue BoE with stale scan!
                    if l == staleGrnBoE then return 120000 end -- 12g green BoE with stale scan!
                    return nil
                end,
                GetAuctionAgeByItemLink = function(_, l)
                    if l == staleBlueBoE or l == staleGrnBoE then return 3 end -- 3 days >= staleDays (2)
                    return 0
                end,
                GetDisenchantPriceByItemLink = function(_, l)
                    if l == deLink then return 40000 end -- 4g DE > 60s vendor
                    return nil
                end,
            },
        },
    }
    ns.db.prices.deductAHCut = false
    ns.db.prices.bopUseDisenchant = false -- even if BoP is valued as VND, DE candidate must stay protected!
    ns.db.prices.vendorOverrides = { [20005] = true, [20008] = true }

    -- Pre-session items in bag 0 before StartSession:
    -- slot 1: gray junk (always sellable even outside session!)
    -- slot 2: baseline Bärenfleisch (MUST stay protected!)
    env.state.bags[0] = {
        slots = 16,
        bagType = 0,
        items = {
            [1] = { itemID = 20001, stackCount = 2, hyperlink = grayLink },
            [2] = { itemID = 20003, stackCount = 2, hyperlink = vndLink },
        },
    }
    env.state.bags[1] = { slots = 16, bagType = 0, items = {} }

    -- Gray junk already sellable when idle/before session starts
    local idleCands = ns.BagActions.ScanMerchant()
    eq(#idleCands, 1, "gray trash sellable even outside session")
    eq(idleCands[1].id, 20001, "gray claw found")

    -- Start session -> snapshots baselineSlots (bag 0:1 and 0:2)
    ns.Tracker.StartSession()

    -- Loot session items
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. vndLink .. " x2.")      -- allowed = 2 (vendor armor)
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tradeVndLink .. " x20.") -- Trade Good falling back to VND -> MUST NEVER auto-sell!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. forcedLink .. " x1.")   -- forcedVendor (explicit user opt-in)
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. overrideLink .. " x1.") -- vendorOverrides[20005] (explicit user opt-in)
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. ahLink .. " x1.")       -- AH item -> keep!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. deLink .. " x1.")       -- DE candidate -> keep!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. epicLink .. " x1.")     -- Epic -> NEVER sell!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. questLink .. " x1.")    -- Quest -> NEVER sell!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. staleBlueBoE .. " x1.") -- Stale blue BoE -> NEVER auto-sell!
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. staleGrnBoE .. " x1.")  -- Stale green BoE -> NEVER auto-sell!
    ns.Tracker.ForceVendorItem(ns.Tracker.ItemKey(forcedLink, 20004))

    -- Place looted + edge-case items in bags
    env.state.bags[0].items[3]  = { itemID = 20003, stackCount = 3, hyperlink = vndLink }     -- MERGED stack (3 > allowed 2) -> MUST NOT SELL!
    env.state.bags[0].items[4]  = { itemID = 20003, stackCount = 2, hyperlink = vndLink }     -- exact session stack (2 <= 2) -> SELL!
    env.state.bags[0].items[5]  = { itemID = 20004, stackCount = 1, hyperlink = forcedLink }  -- forcedVendor -> SELL!
    env.state.bags[0].items[6]  = { itemID = 20005, stackCount = 1, hyperlink = overrideLink }-- vendorOverrides -> SELL!
    env.state.bags[0].items[7]  = { itemID = 20006, stackCount = 1, hyperlink = ahLink }      -- AH item -> KEEP!
    env.state.bags[0].items[8]  = { itemID = 20007, stackCount = 1, hyperlink = deLink }      -- DE candidate -> KEEP!
    env.state.bags[0].items[9]  = { itemID = 20008, stackCount = 1, hyperlink = epicLink }    -- Epic (even w/ override) -> KEEP!
    env.state.bags[0].items[10] = { itemID = 20009, stackCount = 1, hyperlink = questLink }   -- Quest bindType 4 -> KEEP!
    env.state.bags[0].items[11] = { itemID = 20002, stackCount = 1, hyperlink = grayQuest }   -- Gray classID 12 quest -> KEEP!
    env.state.bags[0].items[12] = { itemID = 20010, stackCount = 1, hyperlink = zeroLink }    -- 0c sellPrice -> KEEP!
    env.state.bags[0].items[13] = { itemID = 20001, stackCount = 1, hyperlink = grayLink, isLocked = true } -- locked -> KEEP!
    env.state.bags[0].items[14] = { itemID = 20011, stackCount = 20, hyperlink = tradeVndLink } -- Trade Good w/ VND fallback -> KEEP!
    env.state.bags[0].items[15] = { itemID = 20012, stackCount = 1, hyperlink = staleBlueBoE }  -- Stale 80g blue BoE -> KEEP!
    env.state.bags[0].items[16] = { itemID = 20013, stackCount = 1, hyperlink = staleGrnBoE }   -- Stale green BoE -> KEEP!

    env.FireEvent("BAG_UPDATE_DELAYED")

    -- Selling while merchant is CLOSED does nothing
    eq(ns.BagActions.SellBatch(), 0, "SellBatch blocked when merchant closed")

    -- Open Merchant -> button created lazily & shows exact 3 eligible slots
    -- (gray + VND armor stack + persistent vendorOverride; session-only forcedVendor on Trade Good stays valuation-only!)
    env.FireEvent("MERCHANT_SHOW")
    local btn = env.HIVEFarmMerchantSellBtn
    assert(btn ~= nil, "HIVEFarmMerchantSellBtn created on MERCHANT_SHOW")
    eq(btn:IsShown(), true, "merchant sell button shown when sellable items exist")

    local cands, totalVal, batchCount, batchVal = ns.BagActions.GetMerchantQueue()
    eq(#cands, 3, "exactly 3 eligible slots (gray + VND armor + persistent vendorOverride; session forcedVendor Trade Good kept)")
    eq(batchCount, 3, "batch count 3")
    -- Values: gray 2*2000=4000 + VND armor 2*3000=6000 + override 5000 = 15000 (1g 50s)
    eq(totalVal, 15000, "exact total sell value")
    eq(batchVal, 15000, "exact batch sell value")
    assert(btn.label:GetText():find("Session%-Händlerloot verkaufen %(3", 1) ~= nil, "deDE button label shows batch count")

    -- Combat blocks SellBatch cleanly
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    eq(ns.BagActions.SellBatch(), 0, "SellBatch blocked in combat")
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")

    -- Click button -> sells exactly those 3 slots and preserves every protected slot (incl. session-only forcedVendor leather)!
    btn:Click("LeftButton")
    eq(#env.state.soldItems, 3, "sold 3 items on click")
    eq(btn:IsShown(), false, "button hides once all eligible items sold")
    assert(env.state.bags[0].items[2] ~= nil, "baseline VND slot preserved")
    assert(env.state.bags[0].items[3] ~= nil, "merged stack exceeding session count preserved")
    assert(env.state.bags[0].items[5] ~= nil, "session-only forcedVendor Trade Good (Heavy Leather) preserved at merchant")
    -- Session-only Left-click ToggleForceVendorItem cleanly restores AH valuation on second click
    local leatherKey = ns.Tracker.ItemKey(forcedLink, 20004)
    eq(ns.db.session.items[leatherKey].source, "VND", "leather valued as VND after first ForceVendorItem")
    ns.Tracker.ToggleForceVendorItem(leatherKey)
    eq(ns.db.session.items[leatherKey].forcedVendor, nil, "second click clears forcedVendor")
    eq(ns.db.session.items[leatherKey].source, "ATR", "leather restored to AH valuation after toggle off")
    assert(env.state.bags[0].items[7] ~= nil, "high-AH item preserved")
    assert(env.state.bags[0].items[8] ~= nil, "DE-worthy item preserved")
    assert(env.state.bags[0].items[9] ~= nil, "Epic item preserved")
    assert(env.state.bags[0].items[10] ~= nil, "Quest bindType=4 item preserved")
    assert(env.state.bags[0].items[11] ~= nil, "Quest classID=12 gray item preserved")
    assert(env.state.bags[0].items[12] ~= nil, "0c item preserved")
    assert(env.state.bags[0].items[13] ~= nil, "locked item preserved")
    assert(env.state.bags[0].items[14] ~= nil, "VND-fallback Trade Good (Runecloth) preserved without explicit override")
    assert(env.state.bags[0].items[15] ~= nil, "stale 80g Rare BoE preserved from auto-sell")
    assert(env.state.bags[0].items[16] ~= nil, "stale Uncommon BoE preserved from auto-sell")

    -- Marking stale green BoE explicitly via ForceVendorItem while merchant is OPEN refreshes merchant button live!
    local staleGrnKey = ns.Tracker.ItemKey(staleGrnBoE, 20013)
    ns.Tracker.ToggleForceVendorItem(staleGrnKey)
    eq(btn:IsShown(), true, "merchant sell button appears live after ForceVendorItem on gear")
    local cLive = ns.BagActions.GetMerchantQueue()
    eq(#cLive, 1, "explicitly marked stale green BoE now queued for sell")
    -- Toggling it off (even with unloaded item metadata!) clears source and removes it from merchant button live!
    local savedMeta20013 = env.state.items[20013]
    env.state.items[20013] = nil
    ns.Prices.InvalidateCache()
    ns.Tracker.ToggleForceVendorItem(staleGrnKey)
    eq(ns.db.session.items[staleGrnKey].source, nil, "clearing forcedVendor clears VND source even when metadata unloaded")
    env.state.items[20013] = savedMeta20013
    ns.Prices.InvalidateCache()
    eq(btn:IsShown(), false, "merchant sell button hides live after untoggling ForceVendorItem")

    -- 12-Item Safety Cap (buyback buffer): put 15 gray items in bag 1
    env.state.soldItems = {}
    for s = 1, 15 do
        env.state.bags[1].items[s] = { itemID = 20001, stackCount = 1, hyperlink = grayLink }
    end
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(btn:IsShown(), true, "button reappears on BAG_UPDATE_DELAYED while merchant open")
    local q15, tot15, bc15, bv15 = ns.BagActions.GetMerchantQueue()
    eq(#q15, 15, "15 total sell candidates")
    eq(tot15, 30000, "3g total value")
    eq(bc15, 12, "batch capped at 12 slots")
    eq(bv15, 24000, "batch value reflects first 12 slots only")
    assert(btn.label:GetText():find("%(12", 1) ~= nil, "button label displays capped batch count 12")

    -- Verify tooltip shows buyback cap hint
    btn._scripts.OnEnter(btn)
    local hasCapHint = false
    for i = 1, #env.GameTooltip.lines do
        if tostring(env.GameTooltip.lines[i]):find("Max. 12", 1, true) then
            hasCapHint = true
        end
    end
    assert(hasCapHint, "tooltip displays 12-item buyback protection hint")

    -- 1st click sells exactly 12 slots; 3 remain -> button updates to 3
    btn:Click("LeftButton")
    eq(#env.state.soldItems, 12, "first click sells max 12 items")
    eq(btn:IsShown(), true, "button stays visible for remaining 3 items")
    assert(btn.label:GetText():find("%(3", 1) ~= nil, "button label updates to 3")

    -- 2nd click sells remaining 3 -> button hides
    btn:Click("LeftButton")
    eq(#env.state.soldItems, 15, "second click sells remaining 3 items")
    eq(btn:IsShown(), false, "button hides after all batches sold")

    -- MERCHANT_CLOSED hides button even when items remain
    env.state.bags[1].items[1] = { itemID = 20001, stackCount = 1, hyperlink = grayLink }
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(btn:IsShown(), true, "button shown before close")
    env.FireEvent("MERCHANT_CLOSED")
    eq(btn:IsShown(), false, "MERCHANT_CLOSED hides merchant button")

    -- Verify enUS locale merchant label too
    local envEN = boot({ locale = "enUS" })
    envEN.state.items[20001] = { id = 20001, name = "Broken Claw", link = grayLink, quality = 0, icon = 134100, sellPrice = 2000, bindType = 0, classID = 15 }
    envEN.state.bags[0] = { slots = 8, bagType = 0, items = { [1] = { itemID = 20001, stackCount = 1, hyperlink = grayLink } } }
    envEN.FireEvent("MERCHANT_SHOW")
    assert(envEN.HIVEFarmMerchantSellBtn.label:GetText():find("Sell session vendor loot %(1", 1) ~= nil, "enUS merchant sell label")
end)

-- 19. Shared 26px Context Bag Action (#6): Priority (Drop Junk > DE > Open) & Combat-Lockdown Taint Checks
test("Context Bag Action priority (Junk > DE > Open), safety guards and combat-lockdown taint checks", function()
    local env, ns = boot({ enchanter = true, locale = "deDE" })
    ns.HUD.SetShown(true)
    local grayExpensive = "|cff9d9d9d|Hitem:30001::::::::60:::::::|h[Teurer Müll]|h|r"
    local grayCheap     = "|cff9d9d9d|Hitem:30002::::::::60:::::::|h[Billiger Müll]|h|r"
    local grayQuest     = "|cff9d9d9d|Hitem:30003::::::::60:::::::|h[Graues Quest-Item]|h|r"
    local whiteFiller   = "|cffffffff|Hitem:30004::::::::60:::::::|h[Stoffballen]|h|r"
    local deBlue        = "|cff0070dd|Hitem:30005::::::::60:::::::|h[DE-Streitkolben]|h|r"
    local clamLink      = "|cffffffff|Hitem:30006::::::::60:::::::|h[Große Muschel]|h|r"

    env.state.items[30001] = { id = 30001, name = "Teurer Müll", link = grayExpensive, quality = 0, icon = 134100, sellPrice = 1000, bindType = 0, classID = 15 }
    env.state.items[30002] = { id = 30002, name = "Billiger Müll", link = grayCheap, quality = 0, icon = 134100, sellPrice = 200, bindType = 0, classID = 15 }
    env.state.items[30003] = { id = 30003, name = "Graues Quest-Item", link = grayQuest, quality = 0, icon = 134100, sellPrice = 10, bindType = 4, classID = 12 }
    env.state.items[30004] = { id = 30004, name = "Stoffballen", link = whiteFiller, quality = 1, icon = 132889, sellPrice = 50, bindType = 0, classID = 7 }
    env.state.items[30005] = { id = 30005, name = "DE-Streitkolben", link = deBlue, quality = 3, icon = 133045, sellPrice = 15000, bindType = 1, classID = 2 }
    env.state.items[30006] = { id = 30006, name = "Große Muschel", link = clamLink, quality = 1, icon = 134432, sellPrice = 100, bindType = 0, classID = 15 }

    env.Auctionator = {
        API = {
            v1 = {
                GetDisenchantPriceByItemLink = function(_, l)
                    if l == deBlue then return 50000 end
                    return nil
                end,
            },
        },
    }
    ns.db.prices.deductAHCut = false

    -- 8-slot bag with baseline clam in slot 1 (MUST NOT be opened!)
    env.state.bags[0] = {
        slots = 8,
        bagType = 0,
        items = {
            [1] = { itemID = 30006, stackCount = 1, hyperlink = clamLink, hasLoot = true },
        },
    }
    ns.Tracker.StartSession()

    -- Fill bag to 6/8 slots (2 free slots => low bags <= 2!) with ALL 3 action candidates at once:
    -- slot 2: grayExpensive x1 (1000c)
    -- slot 3: grayCheap x2 (400c total -> cheapest gray stack!)
    -- slot 4: grayQuest x1 (10c, but Quest -> MUST BE IGNORED!)
    -- slot 5: deBlue x1 (DE candidate)
    -- slot 6: session clam x1 (hasLoot = true -> Open candidate)
    env.state.bags[0].items[2] = { itemID = 30001, stackCount = 1, hyperlink = grayExpensive }
    env.state.bags[0].items[3] = { itemID = 30002, stackCount = 2, hyperlink = grayCheap }
    env.state.bags[0].items[4] = { itemID = 30003, stackCount = 1, hyperlink = grayQuest }
    env.state.bags[0].items[5] = { itemID = 30005, stackCount = 1, hyperlink = deBlue }
    env.state.bags[0].items[6] = { itemID = 30006, stackCount = 1, hyperlink = clamLink, hasLoot = true }

    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. deBlue .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. clamLink .. ".")
    env.FireEvent("BAG_UPDATE_DELAYED")

    local junkBtn = ns.HUD.GetJunkButton()
    local secBtn = env.HIVEFarmHUDDisenchantBtn
    assert(junkBtn ~= nil and secBtn ~= nil, "HUD junkBtn and secure overlay exist")

    -- PRIO 1: freeBagSlots == 2 -> Drop Junk wins over DE and Open; NEVER two buttons visible at once!
    eq(ns.Tracker.GetFreeBagSlots(), 2, "2 free bag slots triggers Prio 1")
    local act1 = ns.BagActions.GetHudAction()
    eq(act1.kind, "junk", "Prio 1 is Drop Junk")
    eq(act1.item.slot, 3, "cheapest total gray stack (2x200c=400c < 1x1000c) selected; gray quest ignored")
    eq(junkBtn:IsShown(), true, "junkBtn shown in Prio 1")
    eq(secBtn:IsShown(), false, "secure button hidden in Prio 1 (never 2 buttons at once)")

    -- CursorHasItem() blocks DropJunk safely
    env.state.cursorItem = { bag = 0, slot = 2, info = env.state.bags[0].items[2] }
    local okCur, curReason = ns.BagActions.DropJunk()
    eq(okCur, false, "DropJunk refused when cursor holds an item")
    eq(curReason, "cursor", "cursor reason returned")
    eq(#env.state.deletedItems, 0, "nothing deleted while cursor occupied")
    env.state.cursorItem = nil

    -- Live re-verification guard: if slot 3 silently turned into White item before click -> REFUSE!
    local savedSlot3 = env.state.bags[0].items[3]
    env.state.bags[0].items[3] = { itemID = 30004, stackCount = 1, hyperlink = whiteFiller }
    local okMut, mutReason = ns.BagActions.DropJunk(act1.item)
    eq(okMut, false, "live re-verification blocks deleting mutated non-gray slot")
    eq(mutReason, "changed", "changed itemID detected")
    assert(env.state.bags[0].items[3] ~= nil, "white item NOT deleted")
    -- Restore slot 3 and rescan
    env.state.bags[0].items[3] = savedSlot3
    env.FireEvent("BAG_UPDATE_DELAYED")

    -- Combat-lockdown test in Prio 1 (Junk mode): zero ADDON_ACTION_BLOCKED, click-through respected
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    eq(junkBtn:IsShown(), false, "junkBtn hidden in combat")
    eq(junkBtn:IsMouseEnabled(), false, "junkBtn respects HUD.ApplyCombatMouse()")
    local okCmb, cmbReason = ns.BagActions.DropJunk()
    eq(okCmb, false, "DropJunk blocked in combat")
    eq(cmbReason, "combat", "combat reason")
    ns.HUD.SwapMode()
    ns.HUD.SwapMode()
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(junkBtn:IsShown(), true, "junkBtn restored after combat")

    -- 1 Hardware-Click on junkBtn deletes slot 3 -> free slots becomes 3 (> 2) -> Prio 2 (Disenchant) takes over!
    junkBtn:Click("LeftButton")
    eq(#env.state.deletedItems, 1, "1 gray stack deleted")
    eq(env.state.deletedItems[1].slot, 3, "exact cheapest gray stack deleted")
    eq(env.state.bags[0].items[3], nil, "slot 3 now free")
    eq(ns.Tracker.GetFreeBagSlots(), 3, "3 free bag slots now")

    -- PRIO 2: Disenchant active, junkBtn hidden, secBtn armed with DE macro
    eq(ns.BagActions.GetHudAction().kind, "disenchant", "Prio 2 is Disenchant after freeing bag space")
    eq(junkBtn:IsShown(), false, "junkBtn hidden in Prio 2")
    eq(secBtn:IsShown(), true, "secure button shown in Prio 2")
    eq(secBtn:GetAttribute("macrotext1"), "/cast Entzaubern\n/use 0 5", "DE macro armed")

    -- Combat-lockdown test in Prio 2 (DE mode)
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    ns.HUD.Refresh()
    ns.HUD.SwapMode()
    ns.HUD.SwapMode()
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(secBtn:IsShown(), true, "DE overlay re-armed after combat")

    -- Right-click skips DE -> PRIO 3 (Open Container) takes over on the same secure overlay!
    secBtn:Click("RightButton")
    local act3 = ns.BagActions.GetHudAction()
    eq(act3.kind, "open", "Prio 3 is Open Container once DE queue empties")
    eq(act3.count, 1, "only 1 session clam queued (baseline clam in slot 1 protected!)")
    eq(act3.item.slot, 6, "session clam in slot 6 selected")
    eq(junkBtn:IsShown(), false, "junkBtn hidden in Prio 3")
    eq(secBtn:IsShown(), true, "secure button shown in Prio 3")
    eq(secBtn:GetAttribute("type1"), "macro", "secure macro attribute set for Open")
    eq(secBtn:GetAttribute("macrotext1"), "/use 0 6", "exact /use bag slot macro for Open")
    assert(env.state.stateDrivers[secBtn] and env.state.stateDrivers[secBtn].cond == "[combat] hide; show",
        "SecureStateDriver active for Open mode")
    assert(secBtn.label:GetText():find("Öffnen %(1%)", 1) ~= nil, "deDE Open button label")

    -- Combat-lockdown test in Prio 3 (Open mode): zero ADDON_ACTION_BLOCKED!
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    ns.HUD.Refresh()
    ns.HUD.SwapMode()
    ns.HUD.SwapMode()
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. clamLink .. ".")
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(secBtn:IsShown(), true, "Open overlay re-armed cleanly after combat")
    eq(secBtn:GetAttribute("macrotext1"), "/use 0 6", "Open macro preserved after combat")

    -- Left-click in Open mode must NOT trigger DE pendingCast decrement on random spellcast
    secBtn:Click("LeftButton")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 13262)
    assert(ns.db.session.items[ns.Tracker.ItemKey(clamLink, 30006)] ~= nil, "Open left-click never decrements via DE handler")

    -- Independent gating: showDisenchant = false keeps Open/Junk active; showBagActions = false hides Open/Junk!
    ns.db.hud.showDisenchant = false
    ns.HUD.Refresh()
    eq(secBtn:IsShown(), true, "cfg.showDisenchant=false keeps Open active when showBagActions=true")
    ns.db.hud.showBagActions = false
    ns.HUD.Refresh()
    eq(secBtn:IsShown(), false, "cfg.showBagActions=false hides Open button")
    ns.db.hud.showBagActions = true
    ns.db.hud.showDisenchant = true
    ns.HUD.Refresh()
    eq(secBtn:IsShown(), true, "cfg.showBagActions=true restores Open button")

    -- Right-click in Open mode sets session.skipOpen[key] and hides button
    secBtn:Click("RightButton")
    eq(ns.db.session.skipOpen[ns.Tracker.ItemKey(clamLink, 30006)], true, "right-click records session.skipOpen[key]")
    eq(ns.BagActions.GetHudAction(), nil, "no HUD action left after skipping Open")
    eq(secBtn:IsShown(), false, "secure button hides when Open skipped")
    eq(junkBtn:IsShown(), false, "junk button stays hidden")

    -- Locked mob lockboxes: (a) tooltip LOCKED proactively excluded, (b) UI_ERROR_MESSAGE reactively skips on click
    env.state.bags[0].items[2] = nil -- remove leftover gray junk so low-bag Prio 1 does not shadow Prio 3
    local lockbox1 = "|cff1eff00|Hitem:30007::::::::60:::::::|h[Eiserne Schließkassette]|h|r"
    local lockbox2 = "|cff1eff00|Hitem:30008::::::::60:::::::|h[Verstärkte Schließkassette]|h|r"
    env.state.items[30007] = { id = 30007, name = "Eiserne Schließkassette", link = lockbox1, quality = 2, icon = 132594, sellPrice = 500, bindType = 0, classID = 15 }
    env.state.items[30008] = { id = 30008, name = "Verstärkte Schließkassette", link = lockbox2, quality = 2, icon = 132594, sellPrice = 500, bindType = 0, classID = 15 }
    env.state.bags[0].items[7] = { itemID = 30007, stackCount = 1, hyperlink = lockbox1, hasLoot = true, tooltipLocked = true }
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lockbox1 .. ".")
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(ns.BagActions.GetHudAction(), nil, "tooltip-locked lockbox proactively excluded from Open queue")

    -- Reactive UI_ERROR_MESSAGE skip when tooltip wasn't flagged locked yet
    env.state.bags[0].items[8] = { itemID = 30008, stackCount = 1, hyperlink = lockbox2, hasLoot = true }
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. lockbox2 .. ".")
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(ns.BagActions.GetHudAction().kind, "open", "unlocked-looking lockbox queued before click")
    secBtn:Click("LeftButton")
    env.FireEvent("UI_ERROR_MESSAGE", 1, "Gegenstand ist verschlossen.")
    eq(ns.db.session.skipOpen[ns.Tracker.ItemKey(lockbox2, 30008)], true, "UI_ERROR_MESSAGE auto-skips locked lockbox")
    eq(ns.BagActions.GetHudAction(), nil, "auto-skipped lockbox cleared from HUD slot")

    -- Verify enUS locale labels for Drop Junk & Open
    local envEN, nsEN = boot({ enchanter = false, locale = "enUS" })
    nsEN.HUD.SetShown(true)
    envEN.state.items[30002] = { id = 30002, name = "Cheap Junk", link = grayCheap, quality = 0, icon = 134100, sellPrice = 200, bindType = 0, classID = 15 }
    envEN.state.items[30006] = { id = 30006, name = "Big Clam", link = clamLink, quality = 1, icon = 134432, sellPrice = 100, bindType = 0, classID = 15 }
    envEN.state.bags[0] = { slots = 4, bagType = 0, items = {
        [1] = { itemID = 30002, stackCount = 1, hyperlink = grayCheap },
        [2] = { itemID = 30002, stackCount = 2, hyperlink = grayCheap },
    } }
    nsEN.Tracker.StartSession()
    envEN.state.bags[0].items[3] = { itemID = 30006, stackCount = 1, hyperlink = clamLink, hasLoot = true }
    envEN.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. clamLink .. ".")
    envEN.FireEvent("BAG_UPDATE_DELAYED")
    assert(nsEN.HUD.GetJunkButton().label:GetText():find("Drop junk", 1, true) ~= nil, "enUS Drop junk label")
    -- Locked slot live guard
    envEN.state.bags[0].items[1].isLocked = true
    local okLck = nsEN.BagActions.DropJunk({ bag = 0, slot = 1, id = 30002 })
    eq(okLck, false, "locked slot rejected by live re-verification")
    -- Clear grays -> falls through to Open (1)
    envEN.state.bags[0].items[1] = nil
    envEN.state.bags[0].items[2] = nil
    envEN.FireEvent("BAG_UPDATE_DELAYED")
    assert(envEN.HIVEFarmHUDDisenchantBtn.label:GetText():find("Open %(1%)", 1) ~= nil, "enUS Open label")
end)

-- 20. UI/UX polish: calm number formatting, window "New" needs confirmation, toggle rows clickable
test("UI polish: GPH/zero formatting, window New confirm, clickable toggle rows, trilinear textures", function()
    local env, ns = boot()
    eq(ns.FormatGold(0, true), "0g", "compact zero shows 0g instead of 0c")
    eq(ns.FormatGold(45, true), "45c", "small non-zero copper keeps copper")
    eq(ns.FormatGPH(816000), "82g", "GPH >= 10g rounds to whole gold")
    eq(ns.FormatGPH(95050), "9g 50s", "GPH < 10g keeps silver")
    eq(ns.FormatGPH(12345678), "1,235g", "GPH thousands separator")

    -- Window "New" (session tab) asks "Sure?" first when there is data
    ns.Tracker.StartSession()
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. env.GOLD_AMOUNT:format(3) .. ".")
    ns.Window.Show("session")
    local sess
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f.lootRows and f.slotRows then sess = f; break end
    end
    assert(sess ~= nil, "session page found")
    assert(ns.Tracker.GetStats().hasData, "session has data")
    sess.newBtn:Click()
    assert(ns.Tracker.GetStats().hasData, "first click on window New does not reset")
    eq(sess.newBtn.label:GetText(), ns.L.BTN_CONFIRM, "window New shows Sure?")
    sess.newBtn:Click()
    eq(ns.Tracker.GetStats().hasData, false, "second click resets the session")

    -- Toggle rows: clicking the label row flips the setting (not only the tiny switch)
    ns.Window.Show("hud")
    local hudPage
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f.tFrame and f.partToggles then hudPage = f; break end
    end
    assert(hudPage ~= nil, "hud page found")
    local before = ns.db.hud.frameless and true or false
    hudPage.tFrame:Click()
    eq(ns.db.hud.frameless and true or false, not before, "toggle row click flips frameless")
    hudPage.tFrame:Click()

    -- Addon icon textures are requested with mipmapped TRILINEAR filtering
    local seen = {}
    local origSet
    local probe = env.CreateFrame("Frame", nil, env.UIParent):CreateTexture()
    origSet = probe.SetTexture
    probe.SetTexture = function(self, path, _, _, filter)
        seen.path, seen.filter = path, filter
        return origSet(self, path)
    end
    ns.Media.SetIcon(probe, "gear")
    eq(seen.filter, "TRILINEAR", "icons use trilinear filtering")
    assert(tostring(seen.path):find("Icons\\gear", 1, true), "icon path resolved")
end)

-- 21. Stats tab zone & dungeon icons (EN + deDE umlauts + vector fallback)
test("stats zone icons: EN + deDE umlaut lookup, 20px cropped badge & vector fallback", function()
    local env, ns = boot({ locale = "deDE" })
    eq(ns.Media.ZoneIcon("Stratholme"), "Interface\\Icons\\Spell_Fire_Fire", "Stratholme icon")
    eq(ns.Media.ZoneIcon("Dire Maul"), "Interface\\Icons\\INV_Crown_01", "Dire Maul EN icon")
    eq(ns.Media.ZoneIcon("Düsterbruch"), "Interface\\Icons\\INV_Crown_01", "Dire Maul deDE umlaut icon")
    eq(ns.Media.ZoneIcon("Scholomance"), "Interface\\Icons\\INV_Misc_Bone_Skull_02", "Scholomance icon")
    eq(ns.Media.ZoneIcon("Winterspring"), "Interface\\Icons\\Spell_Frost_FrostNova", "Winterspring EN icon")
    eq(ns.Media.ZoneIcon("Winterquell"), "Interface\\Icons\\Spell_Frost_FrostNova", "Winterspring deDE icon")
    eq(ns.Media.ZoneIcon("Eastern Plaguelands"), "Interface\\Icons\\Spell_Shadow_PlagueCloud", "EPL EN icon")
    eq(ns.Media.ZoneIcon("Östliche Pestländer"), "Interface\\Icons\\Spell_Shadow_PlagueCloud", "EPL deDE umlaut icon")
    eq(ns.Media.ZoneIcon("Unbekannte Testzone"), nil, "unknown zone returns nil for vector fallback")

    ns.db.lifetime.zones["Stratholme"] = {
        name = "Stratholme", isInstance = true, rawCopper = 50000, vendorCopper = 0,
        ahEstCopper = 0, elapsed = 600, runs = 1,
    }
    ns.db.lifetime.zones["Geheime Farmzone"] = {
        name = "Geheime Farmzone", isInstance = false, rawCopper = 10000, vendorCopper = 0,
        ahEstCopper = 0, elapsed = 300, runs = 0,
    }
    ns.Window.Show("stats")
    local statsPage
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f.sortSeg and f.rows then statsPage = f; break end
    end
    assert(statsPage ~= nil, "stats page found")
    eq(statsPage.rows[1]._zone.name, "Stratholme", "row 1 is Stratholme")
    eq(statsPage.rows[1].ico._texture, "Interface\\Icons\\Spell_Fire_Fire", "row 1 uses WoW zone icon")
    eq(statsPage.rows[1].ico:GetWidth(), 20, "known zone icon fills 20x20 inside badge")
    eq(statsPage.rows[2]._zone.name, "Geheime Farmzone", "row 2 is unknown zone")
    assert(tostring(statsPage.rows[2].ico._texture):find("Icons\\world", 1, true), "unknown zone falls back to world vector icon")
    eq(statsPage.rows[2].ico:GetWidth(), 14, "fallback vector icon stays 14x14")
end)

if failed > 0 then
    io.stderr:write(("\n%d passed, %d FAILED\n"):format(passed, failed))
    os.exit(1)
end
print(("HIVEFarm tests ok: %d/%d passed"):format(passed, passed))
