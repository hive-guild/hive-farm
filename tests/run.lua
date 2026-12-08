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

if failed > 0 then
    io.stderr:write(("\n%d passed, %d FAILED\n"):format(passed, failed))
    os.exit(1)
end
print(("HIVEFarm tests ok: %d/%d passed"):format(passed, passed))
