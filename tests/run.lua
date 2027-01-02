-- run.lua: comprehensive Lua 5.1 test suite for HIVE Farm (WoW Forever 16001).
local addonDir = arg[1] or "HIVEFarm"
local stub = dofile("tests/wowstub.lua")

local passed, failed = 0, 0
-- run.lua <addonDir> <part> <parts>: only every n-th test, so that several processes share the suite.
local part, parts, testNo = tonumber(arg[2]) or 1, tonumber(arg[3]) or 1, 0

local function test(name, fn)
    testNo = testNo + 1
    if testNo % parts ~= part % parts then return end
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

local function toastShown(env)
    return env.HIVEFarmDropToast and env.HIVEFarmDropToast:IsShown() or false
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

test("A login refusal arriving before the farmer can enter the world already blocks a reset in town", function()
    for _, event in ipairs({ "UI_ERROR_MESSAGE", "UI_ERROR_POPUP", "CHAT_MSG_SYSTEM", "UI_INFO_MESSAGE" }) do
        local env, ns = stub.LoadAddon(addonDir, { locale = "deDE", playerGUID = "Player-1-D00D" })
        env.FireEvent("ADDON_LOADED", "HIVEFarm")
        local msg = "Ihr habt in letzter Zeit zu viele Instanzen betreten."
        if event == "CHAT_MSG_SYSTEM" then env.FireEvent(event, msg)
        else env.FireEvent(event, 1, msg) end
        local _, count, _, nextIn, denied = ns.Lockouts.GetSlots()
        eq(denied, true, event)
        eq(count, 5)
        eq(nextIn, nil)
        env.FireEvent("PLAYER_LOGIN")
        env.state.resting = true
        env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        eq(ns.Lockouts.CanReset(), false, event)
        eq(#ns.Lockouts.GetSlots(), 0)
        eq(select(5, ns.Lockouts.GetSlots()), true)
        ns.HandleSlash("status")
        assert(env.state.chat[#env.state.chat]:find(ns.VERSION, 1, true))
    end
end)

-- 1. Load-time silence, clean defaults & schema 1->2 migration
test("load-time silence, defaults and schema 1->2 migration", function()
    local env, ns = stub.LoadAddon(addonDir)
    eq(#env.state.frames, 1, "only boot driver at load time")
    env.FireEvent("ADDON_LOADED", "HIVEFarm")
    env.FireEvent("PLAYER_LOGIN")
    eq(ns.db.schema, 6, "schema 6")
    eq(ns.db.hud.showLootTicker, true, "the loot list is on from the start")
    eq(ns.db.hud.lootSort, "value", "the most valuable item leads")
    eq(ns.db.hud.showSplit, false, "the earnings split is a choice")
    eq(ns.db.hud.autoStart, false, "a session starts by hand unless the player wants otherwise")
    eq(ns.db.hud.shown, false, "HUD starts hidden by default on fresh install")
    eq(ns.db.tourSeen, false, "tourSeen starts false while first-launch tour is open")
    eq(ns.db.hud.mode, "compact", "compact tile is default HUD")
    eq(ns.db.hud.lockoutDisplay, "auto", "auto instance display is default")
    eq(ns.db.hud.autoPauseIdle, true, "autoPauseIdle defaults to true")
    eq(ns.db.hud.dropAlert, true, "big-drop alert enabled by default")
    eq(ns.db.hud.dropAlertGold, 20, "20g big-drop threshold by default")
    eq(ns.db.prices.priority[1], "tsm", "TSM first in default priority")
    eq(ns.db.prices.priority[2], "auctionator", "Auctionator second")
    eq(ns.db.prices.enabled.vendor, true, "vendor always enabled")
    eq(ns.Prices.GetMinProfitPct(), 5, "new players start with a 5% margin for auction and disenchant")
    eq(ns.db.prices.deductAHCut, true, "both estimates start net of the auction cut")
    eq(ns.Tracker.GetStats().running, false, "fresh session starts calmly Ready/Idle")

    -- Old schema 1 DB with accidental login bag-scan gear gets wiped cleanly once
    local oldDB = {
        schema = 1,
        hud = { mode = "compact" },
        session = { running = true, itemCopper = 6520000, items = { fake = { count = 1 } } },
    }
    local _, nsM = boot({ savedDB = oldDB })
    eq(nsM.db.schema, 6, "migrated to schema 6")
    eq(nsM.db.hud.lockoutDisplay, "auto", "migration sets auto lockout display")
    eq(nsM.db.hud.autoPauseIdle, true, "migration enables autoPauseIdle once")
    -- 1.4.0 turns the earnings split off once. Whoever wants it back keeps it.
    local _, nsSplit = boot({ savedDB = { schema = 3, tourSeen = true, hud = { showSplit = true, autoPauseIdle = false } } })
    eq(nsSplit.db.schema, 6)
    eq(nsSplit.db.hud.showSplit, false, "the update tidies the tile once")
    eq(nsSplit.db.hud.autoPauseIdle, false, "an opt-out from before stays")
    eq(nsSplit.db.hud.autoStart, false, "the update never starts sessions by itself")
    local _, nsKeep = boot({ savedDB = { schema = 4, tourSeen = true, hud = { showSplit = true } } })
    eq(nsKeep.db.hud.showSplit, true, "a later choice stays")
    -- 1.5.0 turns the loot list on once, for existing installs too. Whoever turns it off again keeps it off.
    for schema = 1, 4 do
        local _, nsLoot = boot({ savedDB = { schema = schema, tourSeen = true, hud = { shown = true, showLootTicker = false } } })
        eq(nsLoot.db.hud.showLootTicker, true, "the update from schema " .. schema .. " turns the loot list on")
        eq(nsLoot.db.hud.lootSort, "value")
        eq(nsLoot.db.schema, 6)
        nsLoot.db.hud.showLootTicker, nsLoot.db.hud.lootSort = false, "latest"
        local _, nsOff = boot({ savedDB = nsLoot.db })
        eq(nsOff.db.hud.showLootTicker, false, "turned off again stays off")
        eq(nsOff.db.hud.lootSort, "latest", "the chosen order stays")
    end
    eq(nsM.Tracker.GetStats().itemCopper, 0, "accidental v0.1.0 bag-scan session cleared")
    eq(nsM.Tracker.GetStats().running, false, "migrated session starts idle")

    -- Existing schema 2 DB with old default autoPauseIdle=false upgrades once (true);
    -- explicit opt-out since schema 3 stays false forever.
    local _, nsM2 = boot({ savedDB = { schema = 2, hud = { autoPauseIdle = false } } })
    eq(nsM2.db.schema, 6, "schema 2 migrated to schema 6")
    eq(nsM2.db.hud.autoPauseIdle, true, "schema 2->3 enables autoPauseIdle")
    local _, nsM3 = boot({ savedDB = { schema = 3, hud = { autoPauseIdle = false } } })
    eq(nsM3.db.hud.autoPauseIdle, false, "explicit schema 3 opt-out preserved")
end)

test("The loot row names the price it counts when the auction scan is old", function()
    -- Old scans below, just above and well above a 40s vendor price
    local cases = {
        { id = 252871, gross = 3995, src = "VND", value = 4000 },
        { id = 252872, gross = 4220, src = "VND", value = 4000 },
        { id = 252873, gross = 20000, src = "ATR", value = 19000 },
        { id = 252874, gross = 20000, src = "VND", value = 4000, blade = true },
    }
    local env, ns = boot({ enchanter = false })
    local prices = {}
    for _, c in ipairs(cases) do
        c.link = "|cff0070dd|Hitem:" .. c.id .. "::::::::60:::::::|h[Item " .. c.id .. "]|h|r"
        prices[c.link] = c.gross
        env.state.items[c.id] = { id = c.id, name = "Item " .. c.id, link = c.link, quality = 3, icon = 134942,
            sellPrice = 4000, bindType = c.blade and 2 or 0, classID = c.blade and 2 or 9 }
    end
    env.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemLink = function(_, link) return prices[link] end,
        GetAuctionAgeByItemLink = function() return 3 end,
    } } }
    ns.Prices.OnAddonLoaded("Auctionator")
    ns.Tracker.StartSession()
    for _, c in ipairs(cases) do ns.Tracker.AddLootedItem(c.link, c.id, 1) end
    ns.Window.Show("session")
    local rows = {}
    for _, page in ipairs(env.state.frames) do
        if page.lootRows and page.pbRows then
            for _, r in ipairs(page.lootRows) do
                if r._entry then rows[r._entry.id] = r end
            end
        end
    end
    for _, c in ipairs(cases) do
        local r = assert(rows[c.id], "row for " .. c.id)
        eq(r._entry.stale, true, "old scan " .. c.id)
        eq(r._entry.source, c.src, "source " .. c.id)
        eq(r._entry.unitValue, c.value, "value " .. c.id)
        eq(r.src:GetText(), c.src == "VND" and ns.L.SRC_CHIP_VND or ns.L.SRC_CHIP_AH .. "!", "chip " .. c.id)
        eq(r._tipSrc, c.src == "VND" and ns.L.SRC_CHIP_VND or "Auctionator!", "tooltip " .. c.id)
    end
end)

-- 2. Price source cascade, AH cut, BoP protection, error isolation, stale detection
test("price priority cascade and BoP / AH cut protection", function()
    local env, ns = boot({ enchanter = true })
    local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
    local bopLink = "|cff0070dd|Hitem:18377::::::::60:::::::|h[Quickstrike Blade]|h|r"
    local grayLink = "|cff9d9d9d|Hitem:9999::::::::60:::::::|h[Broken Fang]|h|r"

    env.state.items[12811] = { name = "Righteous Orb", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0 }
    env.state.items[18377] = { name = "Quickstrike Blade", link = bopLink, quality = 3, icon = 135300, sellPrice = 40000, bindType = 1, classID = 2 }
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
    eq(bsrc, "ATR-DE", "Enchanter BoP uses disenchant over vendor")
    eq(bv, 61750, "BoP DE value respects 5% AH cut on mats")
    eq(bAH, false, "BoP never marked AH")

    -- Non-Enchanter always values BoP honestly at vendor price (never unreachable DE mats)
    env.state.enchanter = false
    ns.Disenchant.RefreshSpellCache()
    local nbv, nbsrc = ns.Prices.Evaluate(bopLink, 18377)
    eq(nbsrc, "VND", "Non-Enchanter BoP uses honest vendor price")
    eq(nbv, 40000, "Non-Enchanter BoP gets vendor copper")
    env.state.enchanter = true
    ns.Disenchant.RefreshSpellCache()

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
    eq(st.gph, 0, "no projection at twenty seconds")
    eq(ns.Tracker.GetStats(env.state.now + 40).gph, 18000000, "exact projection at sixty seconds")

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
    eq(toastShown(env), false, "small drop does not show toast")

    -- Uncached big drop -> requests load, fires toast once ITEM_DATA_LOAD_RESULT arrives
    ns.Tracker.AddLootedItem(bigLink, 14551, 1)
    assert(env.state.requestedLoads[14551], "requested item data load")
    eq(toastShown(env), false, "no toast before item data resolves")

    env.state.items[14551] = { name = "Edgemaster's Handguards", link = bigLink, quality = 4, icon = 132950, sellPrice = 20000, bindType = 0 }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 14551, true)
    local items = ns.Tracker.GetSortedItems()
    eq(items[1].name, "Edgemaster's Handguards", "name updated on async load")
    eq(items[1].totalValue, 10000000, "price updated")
    eq(env.HIVEFarmDropToast:IsShown(), true, "big-drop toast shown for 1000g drop")
    assert(#env.state.sounds >= 1, "coin sound played on big drop")

    -- Finish animation & verify /hf testdrop works too
    env.HIVEFarmDropToast.anim:Finish()
    eq(toastShown(env), false, "toast hides on animation finish")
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
        Utilities = { DBKeyFromLink = function(l, cb)
            cb(l == lootGreen and { "gr:10002:5", "10002" } or { "10002" })
        end },
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == lootAH then return 120000 end -- 12g AH > 2g DE -> must NOT DE!
                    return 9000
                end,
                IsAuctionDataExactByItemLink = function(_, l) return l == lootGreen end,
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

    -- Blizzard only targets the exact bag slot if Disenchant can target an item.
    local hudBtn = env.HIVEFarmHUDDisenchantBtn
    eq(hudBtn:IsShown(), true, "HUD DE overlay shown out of combat")
    eq(hudBtn:GetAttribute("type1"), "spell", "secure spell attribute set")
    eq(hudBtn:GetAttribute("spell1"), 13262, "Disenchant by spell ID")
    eq(hudBtn:GetAttribute("target-bag1"), 0, "backpack")
    eq(hudBtn:GetAttribute("target-slot1"), 3, "target the looted mace")
    eq(hudBtn:GetAttribute("macrotext1"), nil, "no unconditional /use when cast fails")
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
    eq(count, 1, "a new entry uses one slot before first combat")

    env.FireEvent("PLAYER_REGEN_DISABLED")
    _, count = ns.Lockouts.GetSlots()
    eq(count, 1, "activity never counts the entry twice")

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

    -- A vendor trip needs no new slot. A confirmed reset does.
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

    -- The group leader confirms a reset after the offline player returns outside.
    envB.state.now = envB.state.now + 180
    envB.FireEvent("PLAYER_LOGOUT")
    local savedGroupDB = envB.HIVEFarmDB
    local envB2, nsB2 = boot({ now = envB.state.now + 25, charName = "CharB", savedDB = savedGroupDB, skipWorld = true })
    envB2.state.inGroup = true
    envB2.state.isLeader = false
    envB2.state.inInstance = false
    envB2.state.instanceType = "none"
    envB2.FireEvent("PLAYER_ENTERING_WORLD")
    eq(select(2, nsB2.Lockouts.GetSlots()), 2, "logging in outside alone confirms nothing")
    envB2.state.partyUnits.party1 = { name = "LeadChar", realm = "ForeverEU", isLeader = true }
    envB2.FireEvent("CHAT_MSG_ADDON", "HIVEFarm", "RESET:429:Dire Maul", "PARTY", "LeadChar-ForeverEU")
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

    local env2, ns2 = boot({ now = 1700000950, savedDB = savedDB })
    env2.FireEvent("LOADING_SCREEN_DISABLED")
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
    local filtered = ns2.Tracker.GetLifetimeStats(nil, true, "gph")
    eq(#filtered.zones, 2)
    eq(filtered.spotCount, 3)
    eq(filtered.total, byGph.total)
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
    local sortBtns = statsPage.sortSeg.buttons
    eq(#sortBtns, 2, "sort by rate or amount independently of the valuation")
    sortBtns[2]:Click("LeftButton") -- GPH
    eq(statsPage.rows[1]._zone.name, "Dire Maul", "UI sortSeg GPH places Dire Maul first")
    statsPage.spotBasis:Click()
    eq(statsPage.rows[1]._zone.name, "Winterspring", "UI sortSeg Safe/h places Winterspring first")
    sortBtns[1]:Click()
    eq(statsPage.rows[2]._zone.name, "Stratholme", "safe total puts 30g ahead of 2g")
    eq(statsPage.rows[2].val:GetText(), "30g 00s")
    eq(statsPage.rows[3].fillAH:IsShown(), false)
    statsPage.SetView("log")
    eq(statsPage.spotBasis:IsShown(), false)
    statsPage.SetView("all")
    eq(statsPage.rows[2]._zone.name, "Stratholme", "session history preserves the safe basis")
    eq(statsPage.colHeads[6]:GetText(), ns2.L.STATS_COL_TOTAL)
    eq(statsPage.spotBasis.sw._syncOn, true)
    statsPage.spotBasis:Click()
    eq(statsPage.rows[1]._zone.name, "Winterspring", "UI sortSeg Total places Winterspring first")
    eq(statsPage.rows[2]._zone.name, "Dire Maul", "the AH estimate counts again")
    -- Trigger OnEnter tooltip on Dire Maul row (row 2)
    statsPage.rows[2]._scripts.OnEnter(statsPage.rows[2])
    local tipJoined = table.concat(env2.GameTooltip.lines, "\n")
    assert(tipJoined:find("00:12:00", 1, true), "tooltip shows zone elapsed time")
    assert(tipJoined:find(ns2.L.STATS_TIP_CAP5_LBL, 1, true) and tipJoined:find("105g/h", 1, true), "tooltip shows 5/h cap value for instance")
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
    eq(toastShown(envN), false, "no inflated big-drop toast for slow trash BoE")
    nsN.Tracker.AddLootedItem(staleBoE, 20002, 1)
    eq(toastShown(envN), false, "no inflated big-drop toast for stale trash BoE")

    -- Disabling protectTrashBoE restores AH price
    nsN.db.prices.protectTrashBoE = false
    nsN.Prices.InvalidateCache()
    local vOff, sOff, ahOff = nsN.Prices.Evaluate(slowBoE, 20001)
    eq(vOff, 600000, "disabling protectTrashBoE restores TSM AH price")
    eq(sOff, "TSM", "TSM restored when toggle off")
    eq(ahOff, true, "marked AH when toggle off")
    nsN.db.prices.protectTrashBoE = true
    nsN.Prices.InvalidateCache()

    -- B) Keep DE valuation for slow and stale BoEs, but arm only those with a current quote.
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
    eq(toastShown(envE), false, "no inflated big-drop toast for enchanter trash BoEs")
    envE.FireEvent("BAG_UPDATE_DELAYED")
    local deQ = nsE.Disenchant.GetQueue()
    eq(#deQ, 0, "neither stale quotes nor a slow market can justify destroying valuable gear")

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

    -- Normal Left-click opens the price popover (never silently mutates forcedVendor);
    -- Shift+Left-click inserts the item link into chat like everywhere else in WoW.
    local linked
    envN.ChatEdit_InsertLink = function(l) linked = l; return true end
    envN.state.shiftDown = true
    sessPage.lootRows[1]:Click("LeftButton")
    eq(linked, goodBoE, "Shift+left-click links item in chat")
    eq(nsN.Prices.IsVendorOverride(20003), false, "Shift+left-click does NOT set permanent override")
    envN.state.shiftDown = false
    sessPage.lootRows[1]:Click("LeftButton")
    assert(envN.HIVEFarmItemPriceMenu and envN.HIVEFarmItemPriceMenu:IsShown(), "normal left-click opens price popover")
    eq(nsN.Prices.IsVendorOverride(20003), false, "normal left-click does NOT set permanent override")
    eq(nsN.db.session.items[nsN.Tracker.ItemKey(goodBoE, 20003)].forcedVendor, nil, "normal left-click leaves forcedVendor untouched until chosen")
    envN.HIVEFarmItemPriceMenu.sessionBtn:Click("LeftButton")
    eq(nsN.db.session.items[nsN.Tracker.ItemKey(goodBoE, 20003)].forcedVendor, true, "popover session button sets forcedVendor")

    -- Permanent vendor sale override via popover -> shows the sale rule and persists in DB
    local targetRow
    for i = 1, #sessPage.lootRows do
        if sessPage.lootRows[i]._entry and sessPage.lootRows[i]._entry.id == 20003 then
            targetRow = sessPage.lootRows[i]
            break
        end
    end
    assert(targetRow ~= nil, "goodBoE row located")
    targetRow:Click("RightButton")
    envN.HIVEFarmItemPriceMenu.sellSwitch:Click("LeftButton")
    envN.HIVEFarmItemPriceMenu:Hide()
    eq(nsN.Prices.IsVendorOverride(20003), true, "sell switch enables permanent vendor override")
    eq(targetRow.src:GetText(), nsN.L.SRC_CHIP_RULE, "a permanent sale rule has its own label")
    targetRow._scripts.OnEnter(targetRow)
    assert(table.concat(envN.GameTooltip.lines, "\n"):find(nsN.L.TIP_PERM_VENDOR_ACTIVE, 1, true),
        "loot tooltip shows permanent vendor override notice")

    -- Loot another goodBoE while override is active -> valued at vendor & NO Big-Drop Toast
    nsN.db.hud.dropAlertGold = 1 -- even with 1g threshold, permanent override suppresses toast!
    nsN.Tracker.AddLootedItem(goodBoE, 20003, 1)
    eq(toastShown(envN), false, "permanent vendor override suppresses Big-Drop Toast")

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
    eq(env.HIVEFarmTour.hint, nil, "no redundant helper sentence in tour footer")
    eq(env.HIVEFarmTour.laterBtn, nil, "no redundant Later button")
    eq(env.HIVEFarmTour.showHudBtn:IsShown(), true, "Show HUD visible immediately on single page")
    eq(env.HIVEFarmTour.menuBtn:IsShown(), true, "Menu shortcut visible in tour footer")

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

    -- Fresh user clicking close (×) keeps HUD hidden and marks tourSeen = true
    local envLat, nsLat = boot()
    envLat.HIVEFarmTour.closeBtn:Click()
    eq(nsLat.db.tourSeen, true, "Close marks tourSeen = true")
    eq(nsLat.db.hud.shown, false, "Close keeps HUD hidden")
    eq(envLat.HIVEFarmHUD:IsShown(), false, "HIVEFarmHUD stays hidden after Close")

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
    eq(env.HIVEFarmHUD:GetHeight(), 58, "instance micro bar uses compact 2-row height (58px)")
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
    nsR.Media.SetTex(probe, "Interface\\AddOns\\HIVEFarm\\Media\\Zones\\stratholme")
    nsR.Media.SetTex(probe, nsR.Media.ICON_ROUND)
    eq(calls[1].filter, "TRILINEAR", "addon TGA icon uses TRILINEAR")
    eq(calls[1].wrapH, nil, "addon TGA icon passes nil wrapH (matches WoW 1.60.1 convention)")
    eq(calls[2].path, 132789, "numeric Blizzard FileData ID passed through")
    eq(calls[2].filter, nil, "numeric Blizzard FileData ID NEVER passes TRILINEAR")
    eq(calls[3].path, "Interface\\Icons\\Spell_Fire_Fire", "Blizzard Interface\\Icons path passed through")
    eq(calls[3].filter, nil, "Blizzard Interface\\Icons path NEVER passes TRILINEAR")
    eq(calls[4].path, "Interface\\AddOns\\HIVEFarm\\Media\\Zones\\stratholme", "Media\\Zones portrait passed through")
    eq(calls[4].filter, nil, "Media\\Zones\\* boss portraits NEVER pass TRILINEAR")
    eq(calls[5].filter, "TRILINEAR", "Media.ICON_ROUND brand TGA uses TRILINEAR")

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
    envD.state.bags[0] = { slots = 16, bagType = 0, items = {} }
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
    nsD.HUD.SetMode("micro")
    nsD.HUD.SetMode("compact")
    local compactBox, microBox
    for i = 1, #envD.state.frames do
        local f = envD.state.frames[i]
        if f.goalRow and f.lootRows and f.runIco then compactBox = f end
        if f.row1 and f.row2 and f.deSlot then microBox = f end
    end
    assert(compactBox ~= nil and microBox ~= nil, "compactBox and microBox found")
    eq(compactBox.goalRow:IsShown(), true, "inline Gold Goal row visible in compact tile")
    eq(compactBox.goalTxt:GetText(), "50g", "inline Gold Goal names the target")
    compactBox.goalRow:Click()
    eq(compactBox.goalEdit:IsShown(), true, "clicking Gold Goal row opens inline editor")
    compactBox.goalEdit:SetText("200")
    compactBox.goalEdit._scripts.OnEnterPressed(compactBox.goalEdit)
    eq(nsD.db.hud.goldGoal, 200, "inline Gold Goal editor updates goldGoal live to 200g")
    eq(compactBox.goalEdit:IsShown(), false, "inline Gold Goal editor closes after Enter")
    eq(compactBox.goalTxt:GetText(), "200g", "inline Gold Goal follows the edit")
    nsD.db.hud.goldGoal = 50
    nsD.HUD.Refresh()
    eq(compactBox.runIco._texture, 236406, "compact run row uses Chief Ukorz's native icon")
    eq(compactBox.lootRows[1]:IsMouseEnabled(), true, "HUD loot row accepts mouseover")
    local sawLink = nil
    envD.GameTooltip.SetHyperlink = function(_, lnk) sawLink = lnk end
    compactBox.lootRows[1]._scripts.OnEnter(compactBox.lootRows[1])
    eq(sawLink, vestLink, "HUD loot row mouseover shows WoW's item tooltip")
    sawLink = nil
    envD.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    eq(sawLink, vestLink, "Shift builds it anew, so WoW can compare")
    envD.FireEvent("PLAYER_REGEN_DISABLED")
    eq(compactBox.lootRows[1]:IsMouseClickEnabled(), false, "HUD loot row click-through in combat")
    eq(compactBox.lootRows[1]:IsMouseMotionEnabled(), true, "its tooltip works in combat")
    eq(envD.GameTooltip:IsOwned(compactBox.lootRows[1]), true, "an open tooltip survives the pull")
    eq(compactBox.goalRow:IsMouseEnabled(), false, "Gold Goal row click-through in combat")
    envD.FireEvent("PLAYER_REGEN_ENABLED")
    eq(compactBox.lootRows[1]:IsMouseEnabled(), true, "HUD loot row mouseover restored after combat")

    -- Micro mode: DE button visible (incl. label through first-frame nil GetLeft retry), Zul'Farrak icon on row 2, and clickable Gold Goal progress
    nsD.HUD.SetMode("micro")
    nsD.HUD.Refresh()
    eq(microBox.deSlot:IsShown(), true, "micro bar shows context DE action slot")
    eq(envD.HIVEFarmHUDDisenchantBtn:IsShown(), true, "DE overlay armed and shown in micro mode")
    eq(envD.HIVEFarmHUDDisenchantBtn.label:GetText(), "Entzaubern", "DE overlay has uniform action label")
    eq(envD.HIVEFarmHUDDisenchantBtn.countFs:GetText(), "1×", "DE overlay uses dedicated dimmed N× counter")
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
    eq(envD.HIVEFarmHUDDisenchantBtn.label:GetText(), "Entzaubern", "DE label preserved across 0s retry")
    eq(envD.HIVEFarmHUDDisenchantBtn.countFs:GetText(), "1×", "DE N× counter preserved across 0s retry")
    eq(microBox.runIco._texture, 236406, "micro run row uses Chief Ukorz's native icon")
    eq(microBox.total:GetText(), "26g/50g", "micro bar shows compact whole-gold goal progress 26g/50g")
    eq(microBox.goalEdit, nil, "the micro editor is created by the first click")
    -- Opening micro goalEdit with showSessionTotal == false still widens bar enough for 66px edit box
    nsD.db.hud.showSessionTotal = false
    nsD.HUD.Refresh()
    microBox.gphHit:Click()
    eq(microBox.goalEdit:IsShown(), true, "clicking micro Gold Goal opens inline editor")
    assert(microBox.goalEdit:GetFrameLevel() > microBox.gphHit:GetFrameLevel(), "micro goalEdit sits above gphHit")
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
        if env.state.chat[i]:find("Geschätzt 4/5 Instanzen", 1, true)
            and env.state.chat[i]:find("WoW kann den Eintritt noch sperren", 1, true) then
            sawChat = true
        end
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
    nsP.HUD.SetShown(true)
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
    local hasPacingAt3 = false
    for i = 1, #envP.GameTooltip.lines do
        local line = envP.GameTooltip.lines[i]
        if line:find("12:00", 1, true) then hasPacingAt3 = true end
    end
    assert(hasPacingAt3, "12-min cap-pacing hint shown from 3/5 onward")

    -- Combat click-through disables mouse on runBlock & gphBlock, while Start/Pause & New (with 2-click Sure?)
    -- stay safely clickable mid-fight (pure non-secure Lua buttons, zero combat taint).
    nsP.HUD.SetShown(true)
    nsP.HUD.SetMode("micro")
    nsP.HUD.SetMode("compact")
    local microBox = envP.HIVEFarmHUD._children[2]
    envP.state.combat = true
    envP.FireEvent("PLAYER_REGEN_DISABLED")
    eq(compactBox.runBlock:IsMouseEnabled(), false, "runBlock respects combat click-through")
    eq(compactBox.gphBlock:IsMouseEnabled(), false, "gphBlock respects combat click-through")
    eq(compactBox.closeBtn:IsMouseEnabled(), true, "closeBtn stays clickable in combat")
    eq(compactBox.playBtn:IsMouseEnabled(), true, "compact Start button stays clickable in combat while idle")
    eq(compactBox.newBtn:IsMouseEnabled(), true, "compact New button stays clickable in combat")
    eq(microBox.playBtn:IsMouseEnabled(), true, "micro Start button stays clickable in combat while idle")

    -- Clicking Start, Pause, Resume & New -> Sure? mid-fight works cleanly without taint
    compactBox.playBtn:Click("LeftButton")
    eq(nsP.Tracker.GetStats().running, true, "session can be started directly in combat")
    eq(compactBox.playBtn:IsMouseEnabled(), true, "compact Pause stays clickable in combat while running")
    eq(microBox.playBtn:IsMouseEnabled(), true, "micro Pause stays clickable in combat while running")
    compactBox.playBtn:Click("LeftButton")
    eq(nsP.Tracker.GetStats().running, false, "session can be paused directly in combat")
    microBox.playBtn:Click("LeftButton")
    eq(nsP.Tracker.GetStats().running, true, "micro Resume works directly in combat")
    envP.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 2 Gold.")
    compactBox.newBtn:Click("LeftButton")
    eq(compactBox.newBtn.label:GetText(), nsP.L.BTN_CONFIRM, "first New click mid-fight arms Sure? guard")
    compactBox.newBtn:Click("LeftButton")
    eq(nsP.Tracker.GetStats().hasData, false, "second New click mid-fight clears session cleanly without taint")
    eq(nsP.Media.ZoneIcon("Maraudon"), 236432, "Maraudon uses Princess Theradras' native icon")
    envP.state.combat = false
    envP.FireEvent("PLAYER_REGEN_ENABLED")
    eq(compactBox.runBlock:IsMouseEnabled(), true, "runBlock mouse restored out of combat")
    eq(compactBox.gphBlock:IsMouseEnabled(), true, "gphBlock mouse restored out of combat")
end)

-- 16. #7 Gentle Auto-Pause on AFK / Resting city, Secret-Value guard, manual pause preservation & loot auto-resume
test("auto-pause on AFK/resting with Secret-Value guard, manual pause safety and loot auto-resume", function()
    local env, ns = boot({ now = 1700020000, locale = "deDE" })
    ns.HUD.SetShown(true)
    eq(ns.db.hud.autoPauseIdle, true, "autoPauseIdle defaults to true")

    local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Rechtschaffene Kugel]|h|r"
    env.state.items[12811] = { name = "Rechtschaffene Kugel", link = orbLink, quality = 1, icon = 134500, sellPrice = 10000, bindType = 0 }

    ns.Tracker.StartSession()
    -- When explicitly disabled: AFK/resting does NOT pause
    ns.db.hud.autoPauseIdle = false
    env.state.afk = true
    env.FireEvent("PLAYER_FLAGS_CHANGED", "player")
    eq(ns.Tracker.GetStats().running, true, "AFK does not pause when autoPauseIdle is off")
    env.state.afk = false

    -- Re-enable autoPauseIdle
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

    -- Entering resting city auto-pauses with reason "resting" and HUD displays Ruhepause
    env.state.resting = true
    env.FireEvent("PLAYER_UPDATE_RESTING")
    st = ns.Tracker.GetStats()
    eq(st.running, false, "resting city auto-pauses running session")
    eq(st.autoPauseReason, "resting", "autoPauseReason is resting")
    assert(compactBox.clock:GetText():find("Ruhepause", 1, true), "HUD shows Ruhepause")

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
    assert(compactBox.clock:GetText():find("Ruhepause", 1, true), "HUD shows Ruhepause before disabling option")
    ns.db.hud.autoPauseIdle = false
    ns.Tracker.CheckIdleAutoPause()
    st = ns.Tracker.GetStats()
    eq(st.running, false, "remains paused after disabling autoPauseIdle")
    eq(st.autoPauseReason, nil, "autoPauseReason cleared when disabling autoPauseIdle")
    assert(not compactBox.clock:GetText():find("Ruhepause", 1, true), "HUD no longer shows Ruhepause")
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

    -- Single borderless 4px Gold Goal bar in Compact HUD (topbar stays HIVE Red) + Micro topbar + Tooltip + one-shot toast
    local compactBox = env.HIVEFarmHUD._children[1]
    eq(compactBox.goalRow:IsShown(), false, "goalRow hidden when goldGoal == 0")
    eq(compactBox.accentFill, nil, "dead accentFill texture removed from Compact HUD")

    ns.Window.Show("session")
    local eb = env.HIVEFarmGoldGoalInput
    assert(eb, "gold goal EditBox created in Session tab")
    eb:SetFocus()
    eb:SetText("100")
    eb._scripts.OnEnterPressed(eb)
    eq(ns.db.hud.goldGoal, 100, "goldGoal updated to 100g via EditBox")
    eq(compactBox.goalRow:IsShown(), true, "goalRow shown for active gold goal")
    eq(compactBox.goalFill:IsShown(), true, "4px goalFill shown for active gold goal")
    assert(compactBox.goalFill:GetWidth() > 100 and compactBox.goalFill:GetWidth() < 262, "goalFill width reflects ~56% progress")
    eq(ns.db.session.goalAlerted, false, "goalAlerted still false below 100%")

    -- Hover gphBlock -> shows Repair/Consumable breakdown + Gold goal progress & ETA
    compactBox.gphBlock._scripts.OnEnter(compactBox.gphBlock)
    local sawCosts, sawGoal, sawEta = false, false, false
    for i = 1, #env.GameTooltip.lines do
        local l = env.GameTooltip.lines[i]
        if l:find("Verbrauch", 1, true) then sawCosts = true end
        if l:find("100g", 1, true) then sawGoal = true end
        if l:find("Restzeit", 1, true) then sawEta = true end
    end
    assert(sawCosts, "gphBlock tooltip shows Repair/Consumable breakdown")
    assert(sawGoal, "gphBlock tooltip shows gold goal progress")
    assert(sawEta, "gphBlock tooltip shows ETA")

    -- Reach 100g net -> one-shot toast + emerald 100% bar (and MicroBar topbar fills cleanly)
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 50 Gold.")
    eq(ns.db.session.goalAlerted, true, "goalAlerted set at 100%")
    eq(env.HIVEFarmDropToast:IsShown(), true, "gold goal notice toast shown at 100%")
    eq(env.HIVEFarmDropToast.val:GetText(), "100g", "toast shows 100g goal")
    for i = 1, #env.state.timers do
        local t = env.state.timers[i]
        if t.delay == 0 and not t.done then t.done = true; t.cb() end
    end
    eq(compactBox.goalFill:GetWidth(), 262, "goalFill spans full 262px track at 100%")
    ns.HUD.SetMode("micro")
    local microBox = env.HIVEFarmHUD._children[2]
    eq(microBox.accentFill, nil, "dead accentFill texture removed from MicroBar")
    eq(microBox.goalTrack:IsShown(), true, "MicroBar shows dedicated 3px Gold Goal track")
    eq(microBox.goalFill:IsShown(), true, "MicroBar shows dedicated Gold Goal fill")
    ns.HUD.SetMode("compact")
    env.HIVEFarmDropToast.anim:Finish()

    -- More loot past 100g does NOT re-trigger toast
    env.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 10 Gold.")
    eq(toastShown(env), false, "gold goal toast fires only once per session")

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

    -- Resetting goal to 0 restores classic HIVE red accent and hides goalRow
    eb:SetFocus()
    eb:SetText("0")
    eb._scripts.OnEnterPressed(eb)
    eq(ns.db.hud.goldGoal, 0, "goldGoal turned off with 0")
    eq(compactBox.goalRow:IsShown(), false, "goalRow hidden when goal turned off")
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
                    if l == vndLink then return 2500 end -- confirmed below vendor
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
            [3] = { itemID = 20003, stackCount = 1, hyperlink = vndLink },
        },
    }
    env.state.bags[1] = { slots = 16, bagType = 0, items = {} }

    -- Gray junk already sellable when idle/before session starts
    local idleCands = ns.BagActions.ScanMerchant()
    eq(#idleCands, 1, "gray trash sellable even outside session")
    eq(idleCands[1].id, 20001, "gray claw found")

    -- The third slot is an existing stack. Its identity survives a merge.
    ns.Tracker.StartSession()

    -- Loot session items
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. vndLink .. " x4.")      -- two added to old stock, two in a new stack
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
    env.state.bags[0].items[3].stackCount = 3  -- mixed stack -> MUST NOT SELL!
    env.state.bags[0].items[4]  = { itemID = 20003, stackCount = 2, hyperlink = vndLink }     -- two new units on their own GUID -> SELL!
    env.state.bags[0].items[5]  = { itemID = 20004, stackCount = 1, hyperlink = forcedLink }  -- price-only change -> KEEP!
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
    eq(btn.label:GetText(), "Beute verkaufen", "deDE button label shows clean action")
    eq(btn.count:GetText(), "3×", "deDE button count badge shows 3x")
    eq(btn.value:GetText(), "+1g 50s", "deDE button gold payout shows +1g 50s")

    -- Combat blocks SellBatch cleanly
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    eq(ns.BagActions.SellBatch(), 0, "SellBatch blocked in combat")
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")

    -- Confirm the three actual sales. A locked item still needs another bag update.
    btn:Click("LeftButton")
    eq(#env.state.soldItems, 3, "sold 3 items on click")
    eq(btn:IsShown(), true, "button stays subtly visible while merchant stays open")
    eq(btn._disabled, true, "button dims once all eligible items sold")
    eq(btn.label:GetText(), "3 verkauft", "report confirmed sales only")
    eq(btn.value:GetText(), ns.L.MERCHANT_CHECKING, "locked items never count as a sale")
    eq(btn.count:IsShown(), false, "count hidden in empty state")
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

    -- A value override is not consent to sell. Shift-click opts into selling separately.
    local staleGrnKey = ns.Tracker.ItemKey(staleGrnBoE, 20013)
    ns.Tracker.ToggleForceVendorItem(staleGrnKey)
    eq(btn:IsShown(), true, "merchant sell button remains visible")
    local cLive = ns.BagActions.GetMerchantQueue()
    eq(#cLive, 0, "changing a price never authorizes sale of a stale green BoE")
    ns.Tracker.ToggleVendorOverride(staleGrnKey, 20013)
    eq(#ns.BagActions.GetMerchantQueue(), 1, "explicit selling override is honored")
    ns.Tracker.ToggleVendorOverride(staleGrnKey, 20013)
    eq(#ns.BagActions.GetMerchantQueue(), 0, "revoking sale permission immediately protects the drop")
    ns.Tracker.ToggleForceVendorItem(staleGrnKey)
    -- Toggling it off (even with unloaded item metadata!) clears source and removes it from merchant button live!
    local savedMeta20013 = env.state.items[20013]
    env.state.items[20013] = nil
    ns.Prices.InvalidateCache()
    ns.Tracker.ToggleForceVendorItem(staleGrnKey)
    eq(ns.db.session.items[staleGrnKey].source, nil, "clearing forcedVendor clears VND source even when metadata unloaded")
    env.state.items[20013] = savedMeta20013
    ns.Prices.InvalidateCache()
    eq(btn:IsShown(), true, "merchant sell button stays subtly visible after untoggling ForceVendorItem")
    eq(btn._disabled, true, "merchant sell button returns to dimmed state when queue empties")
    eq(btn.label:GetText(), "3 verkauft", "changing a price is not a sale")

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
    eq(btn.count:GetText(), "12/15", "button count badge displays capped batch ratio 12/15")
    eq(btn.value:GetText(), "+2g 40s", "button gold payout displays capped batch value +2g 40s")

    -- Verify tooltip shows buyback cap hint
    btn._scripts.OnEnter(btn)
    local hasCapHint = false
    for i = 1, #env.GameTooltip.lines do
        if tostring(env.GameTooltip.lines[i]):find("Rückkauflimit", 1, true) then
            hasCapHint = true
        end
    end
    assert(hasCapHint, "tooltip displays 12-item buyback protection hint")

    -- 1st click sells exactly 12 slots; 3 remain -> button updates to 3
    btn:Click("LeftButton")
    eq(#env.state.soldItems, 12, "first click sells max 12 items")
    eq(btn:IsShown(), true, "button stays visible for remaining 3 items")
    eq(btn.label:GetText(), "Mehr verkaufen", "prompt for the next deliberate click")
    eq(btn.count:GetText(), "3×", "button count updates to 3x")
    eq(btn.value:GetText(), "+60s", "button gold payout updates to +60s")

    -- Second batch sells the remaining three. Report the total for this merchant visit.
    btn:Click("LeftButton")
    eq(#env.state.soldItems, 15, "second click sells remaining 3 items")
    eq(btn:IsShown(), true, "button stays visible in dimmed state after all batches sold")
    eq(btn._disabled, true, "button disabled after all batches sold")
    eq(btn.label:GetText(), "18 verkauft", "all three batches accounted for")

    -- MERCHANT_CLOSED hides button even when items remain
    env.state.bags[1].items[1] = { itemID = 20001, stackCount = 1, hyperlink = grayLink }
    env.FireEvent("BAG_UPDATE_DELAYED")
    eq(btn:IsShown(), true, "button shown before close")
    eq(btn._disabled, false, "button re-enabled when sellable item returns")
    env.FireEvent("MERCHANT_CLOSED")
    eq(btn:IsShown(), false, "MERCHANT_CLOSED hides merchant button")

    -- Verify enUS locale: persistent dimmed state when another addon auto-sells grays with no active session
    local envEN, nsEN = boot({ enchanter = false, locale = "enUS" })
    local blueBoP = "|cff0070dd|Hitem:20020::::::::60:::::::|h[Maraudon Boss Bracers]|h|r"
    envEN.state.items[20001] = { id = 20001, name = "Broken Claw", link = grayLink, quality = 0, icon = 134100, sellPrice = 2000, bindType = 0, classID = 15 }
    envEN.state.items[20020] = { id = 20020, name = "Maraudon Boss Bracers", link = blueBoP, quality = 3, icon = 132600, sellPrice = 25000, bindType = 1, classID = 4 }
    envEN.state.bags[0] = { slots = 8, bagType = 0, items = { [1] = { itemID = 20001, stackCount = 1, hyperlink = grayLink } } }
    envEN.FireEvent("MERCHANT_SHOW")
    eq(envEN.HIVEFarmMerchantSellBtn.label:GetText(), "Sell loot", "enUS merchant sell label")
    eq(envEN.HIVEFarmMerchantSellBtn.count:GetText(), "1×", "enUS merchant sell count")
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "+20s", "enUS merchant sell payout")
    -- Another addon sells the gray item automatically -> button stays visible, dimmed with "No session"
    envEN.state.bags[0].items[1] = nil
    envEN.FireEvent("BAG_UPDATE_DELAYED")
    eq(envEN.HIVEFarmMerchantSellBtn:IsShown(), true, "merchant button stays visible after another addon sells grays")
    eq(envEN.HIVEFarmMerchantSellBtn._disabled, true, "merchant button dims when nothing left to sell")
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "No session", "enUS dimmed state shows No session when idle")
    -- Starting a session while merchant stays open updates dimmed label live, and farmed BoP Blue stays queued even after grays sell
    nsEN.Tracker.StartSession()
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "Nothing to sell", "starting a session never claims a sale")
    envEN.FireEvent("MERCHANT_CLOSED")
    -- Pre-existing copy of the same Blue BoP in slot 1 (own gear) MUST stay protected even across ResetSession!
    envEN.state.bags[0].items[1] = { itemID = 20020, stackCount = 1, hyperlink = blueBoP }
    nsEN.Tracker.ResetSession(true) -- snapshots bag 0:1 as baseline own gear
    envEN.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. blueBoP .. ".")
    envEN.state.bags[0].items[2] = { itemID = 20020, stackCount = 1, hyperlink = blueBoP }
    envEN.state.bags[0].items[3] = { itemID = 20001, stackCount = 1, hyperlink = grayLink }
    -- End the session BEFORE visiting the merchant (HUD goes back to Ready, session.items wiped!)
    nsEN.Tracker.ResetSession(false)
    eq(nsEN.db.session.running, false, "session ended (back on Ready)")
    -- Open merchant: NEVER auto-sells; another addon sells the gray item -> farmed Blue BoP STILL stays queued on Sell button!
    envEN.state.soldItems = {}
    envEN.FireEvent("MERCHANT_SHOW")
    eq(#envEN.state.soldItems, 0, "MERCHANT_SHOW never sells automatically")
    envEN.state.bags[0].items[3] = nil -- another addon auto-sold the gray junk
    envEN.FireEvent("BAG_UPDATE_DELAYED")
    eq(envEN.HIVEFarmMerchantSellBtn:IsShown(), true, "sell button stays active for saved Blue BoP after grays sold")
    eq(envEN.HIVEFarmMerchantSellBtn._disabled, false, "sell button stays enabled after session ended")
    eq(envEN.HIVEFarmMerchantSellBtn.count:GetText(), "1×", "only the 1 farmed Blue BoP queued (own baseline slot 1 protected)")
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "+2g 50s", "Blue BoP vendor payout shown after session ended")
    -- Even starting Session 2 and farming a 2nd Blue BoP + ending Session 2 preserves BOTH farmed Blues and protects slot 1!
    envEN.FireEvent("MERCHANT_CLOSED")
    nsEN.Tracker.StartSession()
    envEN.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. blueBoP .. ".")
    envEN.state.bags[0].items[4] = { itemID = 20020, stackCount = 1, hyperlink = blueBoP }
    nsEN.Tracker.ResetSession(false)
    envEN.FireEvent("MERCHANT_SHOW")
    eq(envEN.HIVEFarmMerchantSellBtn.count:GetText(), "2×", "both Session 1 & Session 2 farmed Blue BoPs preserved")
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "+5g 00s", "combined 5g vendor payout for both farmed Blues")
    -- Explicit click sells ONLY the 2 farmed Blues (slots 2 & 4), leaving own slot 1 untouched, and reports two actual sales.
    envEN.HIVEFarmMerchantSellBtn:Click("LeftButton")
    eq(#envEN.state.soldItems, 2, "explicit click sells both saved farmed Blues")
    assert(envEN.state.bags[0].items[1] ~= nil, "own pre-existing Blue in slot 1 remains strictly untouched")
    assert(envEN.state.bags[0].items[2] == nil and envEN.state.bags[0].items[4] == nil, "both farmed Blues sold")
    eq(envEN.HIVEFarmMerchantSellBtn:IsShown(), true, "button stays subtly visible after selling saved Blues")
    eq(envEN.HIVEFarmMerchantSellBtn._disabled, true, "button dims after selling saved Blues")
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "2 sold", "counts only confirmed sales on this visit")
    envEN.FireEvent("MERCHANT_CLOSED")
    eq(envEN.HIVEFarmMerchantSellBtn:IsShown(), false, "enUS button hides on MERCHANT_CLOSED")

    -- Manual removal from bags prunes pendingVendor so a later unrelated loot is never ambushed
    nsEN.Tracker.StartSession()
    envEN.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. blueBoP .. ".")
    envEN.state.bags[0].items[5] = { itemID = 20020, stackCount = 1, hyperlink = blueBoP }
    nsEN.Tracker.ResetSession(false)
    envEN.state.bags[0].items[5] = nil -- manually sold/equipped/banked outside HIVE button
    envEN.FireEvent("BAG_UPDATE_DELAYED")
    envEN.state.bags[0].items[6] = { itemID = 20020, stackCount = 1, hyperlink = blueBoP } -- unrelated drop later outside session
    envEN.FireEvent("MERCHANT_SHOW")
    eq(envEN.HIVEFarmMerchantSellBtn._disabled, true, "pruned pendingVendor never ambushes later unrelated loot")
    eq(envEN.HIVEFarmMerchantSellBtn.value:GetText(), "No session", "shows No session when nothing pending")
    envEN.FireEvent("MERCHANT_CLOSED")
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

    -- Combat-lockdown test in Prio 1 (Junk mode): zero ADDON_ACTION_BLOCKED, click-through respected,
    -- while HUD mode swap & options menu stay safely clickable even mid-combat (incl. first-time window build)
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    eq(junkBtn:IsShown(), false, "junkBtn hidden in combat")
    eq(junkBtn:IsMouseEnabled(), false, "junkBtn respects HUD.ApplyCombatMouse()")
    ns.HUD.SetMode("micro")
    ns.HUD.SetMode("compact")
    local cBox, mBox
    for i = 1, #env.state.frames do
        local fr = env.state.frames[i]
        if fr.swapBtn and fr.winBtn and fr.lootRows then cBox = fr end
        if fr.swapBtn and fr.winBtn and fr.pipBox then mBox = fr end
    end
    assert(cBox and mBox, "compact & micro HUD frames found for combat mouse check")
    eq(cBox.swapBtn:IsMouseEnabled(), true, "compact HUD swap button stays clickable in combat")
    eq(cBox.winBtn:IsMouseEnabled(), true, "compact HUD options button stays clickable in combat")
    eq(mBox.swapBtn:IsMouseEnabled(), true, "micro HUD swap button stays clickable in combat")
    eq(mBox.winBtn:IsMouseEnabled(), true, "micro HUD options button stays clickable in combat")
    ns.Window.Show("hud")
    eq(env.HIVEFarmWindow:IsShown(), true, "options window opens cleanly mid-combat on first build without taint")
    ns.Window.Toggle()
    local okCmb, cmbReason = ns.BagActions.DropJunk()
    eq(okCmb, false, "DropJunk blocked in combat")
    eq(cmbReason, "combat", "combat reason")
    ns.HUD.SwapMode()
    ns.HUD.SwapMode()
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(junkBtn:IsShown(), true, "junkBtn restored after combat")

    local junkWidth, junkHeight = junkBtn:GetWidth(), junkBtn:GetHeight()
    -- Deletion on a shared action slot needs a second deliberate click on that exact stack.
    junkBtn:Click("LeftButton")
    eq(#env.state.deletedItems, 0, "the first click is a preview")
    eq(junkBtn.label:GetText(), junkBtn._junk.stackCount .. "× " .. junkBtn._junk.name)
    eq(junkBtn.valFs:GetText(), ns.L.JUNK_CONFIRM, "asks before deleting")
    eq(junkBtn:GetWidth(), junkWidth)
    eq(junkBtn:GetHeight(), junkHeight)
    assert(table.concat(env.GameTooltip.lines):find(junkBtn._junk.name, 1, true))
    eq(junkBtn._bgCol, ns.UI.COLOR.emberBg, "calm emberBg with ember border while the next click deletes")
    junkBtn:Click("LeftButton")
    eq(#env.state.deletedItems, 1, "1 gray stack deleted")
    eq(env.state.deletedItems[1].slot, 3, "exact cheapest gray stack deleted")
    eq(env.state.bags[0].items[3], nil, "slot 3 now free")
    eq(ns.Tracker.GetFreeBagSlots(), 3, "3 free bag slots now")

    -- PRIO 2: Disenchant active, junkBtn hidden, secBtn armed with DE macro
    eq(ns.BagActions.GetHudAction().kind, "disenchant", "Prio 2 is Disenchant after freeing bag space")
    eq(junkBtn:IsShown(), false, "junkBtn hidden in Prio 2")
    eq(secBtn:IsShown(), true, "secure button shown in Prio 2")
    eq(secBtn:GetAttribute("type1"), "spell", "secure DE action")
    eq(secBtn:GetAttribute("spell1"), 13262, "Disenchant")
    eq(secBtn:GetAttribute("target-bag1"), 0, "DE backpack")
    eq(secBtn:GetAttribute("target-slot1"), 5, "DE slot")
    eq(secBtn:GetAttribute("macrotext1"), nil, "no leftover macro")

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
    eq(secBtn.label:GetText(), "Öffnen", "deDE Open button label (uniform left-aligned action)")
    eq(secBtn.valFs:IsShown(), false, "deDE Open button hides gold valFs")
    eq(secBtn.countFs:IsShown(), true, "deDE Open button shows dimmed countFs")
    eq(secBtn.countFs:GetText(), "1×", "deDE Open button right-aligned dimmed count")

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
    -- The earlier clam never produced a loot window. A fresh click must
    -- work again after the three-second window for that attempt expires.
    env.state.now = env.state.now + 4
    local clicks = #env.state.secureClicks
    secBtn:Click("LeftButton")
    eq(#env.state.secureClicks, clicks + 1, "the lockbox can be tried after a missing window")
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
    assert(nsEN.HUD.GetJunkButton().label:GetText():find("Delete junk", 1, true) ~= nil, "enUS Delete junk label")
    -- Locked slot live guard
    envEN.state.bags[0].items[1].isLocked = true
    local okLck = nsEN.BagActions.DropJunk({ bag = 0, slot = 1, id = 30002 })
    eq(okLck, false, "locked slot rejected by live re-verification")
    -- Clear grays -> falls through to Open (1)
    envEN.state.bags[0].items[1] = nil
    envEN.state.bags[0].items[2] = nil
    envEN.FireEvent("BAG_UPDATE_DELAYED")
    eq(envEN.HIVEFarmHUDDisenchantBtn.label:GetText(), "Open", "enUS Open button label (uniform left-aligned action)")
    eq(envEN.HIVEFarmHUDDisenchantBtn.valFs:IsShown(), false, "enUS Open button hides gold valFs")
    eq(envEN.HIVEFarmHUDDisenchantBtn.countFs:IsShown(), true, "enUS Open button shows dimmed countFs")
    eq(envEN.HIVEFarmHUDDisenchantBtn.countFs:GetText(), "1×", "enUS Open button right-aligned dimmed count")
end)

-- 20. UI/UX polish: calm number formatting, window "New" needs confirmation, toggle rows clickable
test("UI polish: GPH/zero formatting, window New confirm, clickable toggle rows, trilinear textures", function()
    local env, ns = boot()
    eq(ns.FormatGold(0, true), "0g", "compact zero shows 0g instead of 0c")
    eq(ns.FormatGold(45, true), "45c", "small non-zero copper keeps copper")
    eq(ns.FormatGPH(816000), "82g", "GPH >= 10g rounds to whole gold")
    eq(ns.FormatGPH(95050), "9g 50s", "GPH < 10g keeps silver")
    eq(ns.FormatGPH(12345678), "1.235g", "GPH thousands separator (deDE)")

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
    eq(ns.Media.ZoneIcon("Stratholme"), "Interface\\AddOns\\HIVEFarm\\Media\\Zones\\stratholme", "Stratholme endboss icon")
    eq(ns.Media.ZoneIcon("Dire Maul"), 132767, "Dire Maul EN native icon")
    eq(ns.Media.ZoneIcon("Düsterbruch"), 132767, "Dire Maul deDE umlaut native icon")
    eq(ns.Media.ZoneIcon("Scholomance"), 133728, "Scholomance native icon")
    eq(ns.Media.ZoneIcon("Molten Core"), 254652, "Molten Core EN endboss icon")
    eq(ns.Media.ZoneIcon("Geschmolzener Kern"), 254652, "Molten Core deDE endboss icon")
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
    eq(statsPage.rows[1].ico._texture, "Interface\\AddOns\\HIVEFarm\\Media\\Zones\\stratholme", "row 1 uses custom dungeon endboss icon")
    eq(statsPage.rows[1].ico:GetWidth(), 24, "known zone icon fills 24x24 inside 26px badge")
    eq(statsPage.rows[2]._zone.name, "Geheime Farmzone", "row 2 is unknown zone")
    eq(statsPage.rows[2].ico._farmGlyph, "world", "unknown zone falls back to world vector icon")
    assert(math.abs(statsPage.rows[2].ico:GetWidth() - 14) < 0.5, "fallback vector icon stays at 14, on whole pixels")
end)

-- 23. Auto-pause teleport/zone hardening, stale corpse-run cleanup, non-Enchanter BoP vendor sell,
--     price drag-and-drop reorder, and foreground interactive Tour (Compact <-> Micro)
test("auto-pause zone/delayed check, stale run cleanup, non-Enchanter BoP sell, price DnD & interactive Tour", function()
    -- (a) Auto-pause fires on ZONE_CHANGED_NEW_AREA, delayed 1s check after PLAYER_ENTERING_WORLD,
    --     and active 1s ticker; stuck corpse-paused run finishes when porting alive to Orgrimmar
    local env, ns = boot({ locale = "enUS", now = 1700000000, enchanter = false })
    ns.db.hud.autoPauseIdle = true
    ns.Tracker.StartSession()

    -- Enter Zul'Farrak and die -> corpse-paused run
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 209
    env.state.instanceName = "Zul'Farrak"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.state.now = env.state.now + 120
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.state.deadOrGhost = true
    env.FireEvent("PLAYER_ENTERING_WORLD")
    eq(ns.Tracker.GetRunState().active, true, "corpse-paused run stays active while ghost outside")
    eq(ns.Tracker.GetRunState().paused, true, "corpse-paused run is paused")

    -- Hearthstone to an inn (Gadgetzan) alive, where IsResting() lags on initial PLAYER_ENTERING_WORLD frame!
    env.state.deadOrGhost = false
    env.state.resting = false
    env.state.zoneName = "Tanaris"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    eq(ns.Tracker.GetRunState().active, false, "stuck corpse-paused run finishes on alive loading screen outside instance")
    eq(ns.Tracker.GetStats().running, false, "a dungeon session pauses outside, before the resting state settles")
    eq(ns.Tracker.GetStats().autoPauseReason, "outside", "paused for being outside")

    -- 1s later IsResting() becomes true -> delayed C_Timer.After check pauses cleanly!
    env.state.resting = true
    local firedDelayed = false
    for i = 1, #env.state.timers do
        local tm = env.state.timers[i]
        if tm and tm.delay == 1.0 and tm.cb then
            tm.cb()
            firedDelayed = true
        end
    end
    eq(firedDelayed, true, "delayed 1s post-teleport resting check scheduled & ran")
    eq(ns.Tracker.GetStats().running, false, "session auto-paused once resting settled after teleport")
    eq(ns.Tracker.GetStats().autoPauseReason, "resting", "autoPauseReason is resting")

    -- Leaving the inn is not farming yet. The next dungeon or a click goes on.
    env.state.resting = false
    env.state.zoneName = "Durotar"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    eq(ns.Tracker.GetStats().running, false, "leaving the inn doesn't start the clock in the open world")
    eq(ns.Tracker.GetStats().autoPauseReason, "outside", "back to waiting outside")
    ns.Tracker.TogglePause()
    eq(ns.Tracker.GetStats().running, true, "a click farms out here")

    -- Hearthstone/Portal straight into Orgrimmar pauses IMMEDIATELY via capital-city zone fallback even if IsResting() is false!
    env.state.resting = false
    env.state.zoneName = "Orgrimmar"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    eq(ns.Tracker.GetStats().running, false, "Orgrimmar capital fallback pauses immediately even when IsResting() lags")
    eq(ns.Tracker.GetStats().autoPauseReason, "resting", "Orgrimmar fallback sets resting autoPauseReason")
    env.state.zoneName = "Durotar"
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    eq(ns.Tracker.GetStats().running, false, "leaving Orgrimmar doesn't start the clock either")
    eq(ns.Tracker.GetStats().autoPauseReason, "loot", "an open world session waits for its first drop")
    env.FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver.")
    eq(ns.Tracker.GetStats().running, true, "the first drop goes on")

    -- Enter inn -> ZONE_CHANGED_INDOORS pauses cleanly
    env.state.resting = true
    env.FireEvent("ZONE_CHANGED_INDOORS")
    eq(ns.Tracker.GetStats().running, false, "ZONE_CHANGED_INDOORS pauses when entering inn")

    -- Active 1s ticker also catches resting transition while running
    env.state.resting = false
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver.")
    eq(ns.Tracker.GetStats().running, true, "running outside")
    env.state.resting = true
    for i = 1, #env.state.tickers do env.state.tickers[i].cb() end
    eq(ns.Tracker.GetStats().running, false, "active 1s ticker catches resting city auto-pause")

    -- (b) Non-Enchanter BoP gear tagged ATR-DE is sellable at merchant; Enchanter BoP DE stays protected
    local envNE, nsNE = boot({ locale = "enUS", enchanter = false })
    local bopLink = "|cnIQ3:|Hitem:18083::::::::60:::::::|h[Jumanza Grips]|h|r"
    envNE.state.items[18083] = { id = 18083, name = "Jumanza Grips", link = bopLink, quality = 3, icon = 132943, sellPrice = 10000, bindType = 1, classID = 4 }
    envNE.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemLink = function() return nil end,
        GetDisenchantPriceByItemLink = function(_, l) if l == bopLink then return 25000 end end,
    } } }
    nsNE.db.prices.bopUseDisenchant = true
    envNE.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    nsNE.Tracker.StartSession()
    envNE.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. bopLink .. ".")
    envNE.state.bags[0].items[1] = { itemID = 18083, stackCount = 1, hyperlink = bopLink, isBound = true }
    envNE.FireEvent("BAG_UPDATE_DELAYED")
    envNE.FireEvent("MERCHANT_SHOW")
    local neCands = nsNE.BagActions.GetMerchantQueue()
    eq(#neCands, 1, "non-Enchanter BoP drop valued as ATR-DE is included in merchant sell batch")
    eq(envNE.HIVEFarmMerchantSellBtn:IsShown(), true, "merchant sell button shown for non-Enchanter BoP drop")

    -- (c) Price priority MovePriorityTo + drag-and-drop reorder in Prices tab
    nsNE.Window.Show("prices")
    local pricesPage
    for i = 1, #envNE.state.frames do
        local f = envNE.state.frames[i]
        if f.srcRows and f._updateDragPreview then pricesPage = f; break end
    end
    assert(pricesPage ~= nil, "prices page with drag-and-drop found")
    pricesPage.srcBox.GetTop = function() return 600 end
    -- Only installed sources have a row. The uninstalled ones keep their place in the saved order.
    envNE.TSM_API = { GetCustomPriceValue = function() return nil end }
    nsNE.Prices.InvalidateCache()
    nsNE.Window.Refresh()
    eq(pricesPage.srcRows[1]._key, "tsm")
    eq(pricesPage.srcRows[2]._key, "auctionator")
    eq(pricesPage.srcRows[3]._key, "vendor")
    eq(#pricesPage.srcRows, 3, "only installed price sources allocate rows")
    eq(pricesPage.srcRows[3].upBtn:IsShown(), false, "vendor stays pinned at the bottom")
    pricesPage.srcRows[2].upBtn:Click()
    eq(nsNE.db.prices.priority[1], "auctionator", "arrow swaps installed auction sources")
    eq(nsNE.db.prices.priority[2], "tsm")
    pricesPage.srcRows[1].downBtn:Click()
    eq(nsNE.db.prices.priority[1], "tsm")
    eq(nsNE.db.prices.priority[2], "auctionator")
    pricesPage.srcRows[2]._scripts.OnDragStart(pricesPage.srcRows[2])
    pricesPage._updateDragPreview(594) -- 6 below the box's top: first row
    pricesPage.srcRows[2]._scripts.OnDragStop(pricesPage.srcRows[2])
    eq(nsNE.db.prices.priority[1], "auctionator", "dragging row 2 to top moves auctionator to #1")
    eq(nsNE.db.prices.priority[2], "tsm", "previous #1 shifts cleanly to #2")
    eq(pricesPage._scripts.OnUpdate, nil, "OnUpdate cleared immediately after drag stop")

    -- Cancelling drag via OnHide leaves order untouched and clears OnUpdate
    pricesPage.srcRows[2]._scripts.OnDragStart(pricesPage.srcRows[2])
    pricesPage._updateDragPreview(594)
    pricesPage:Hide()
    eq(nsNE.db.prices.priority[1], "auctionator", "OnHide cancels drag without reordering")
    eq(pricesPage._scripts.OnUpdate, nil, "OnHide clears drag OnUpdate")

    -- (d) Tour opens above Window (FULLSCREEN_DIALOG > DIALOG) and lets user swap Compact <-> Micro
    local envT, nsT = boot({ locale = "enUS" })
    nsT.Window.Show("session")
    nsT.Tour.Show()
    eq(envT.HIVEFarmTour:GetFrameStrata(), "FULLSCREEN_DIALOG", "Tour strata sits above Window DIALOG")
    eq(envT.HIVEFarmWindow:GetFrameStrata(), "DIALOG", "Window remains on DIALOG strata")
    eq(nsT.Tour.GetSelectedMode(), "compact", "Tour defaults to compact tile preview")
    eq(envT.HIVEFarmTour.demoCompact:IsShown(), true, "Compact preview visible initially")
    eq(envT.HIVEFarmTour.demoMicro, nil, "Micro preview is built on demand")

    -- Swap via in-preview swap button -> Micro bar
    envT.HIVEFarmTour.demoCompact.swapBtn:Click()
    eq(nsT.Tour.GetSelectedMode(), "micro", "Tour swaps to micro bar")
    eq(envT.HIVEFarmTour.demoCompact:IsShown(), false, "Compact preview hidden after swap")
    eq(envT.HIVEFarmTour.demoMicro:IsShown(), true, "Micro preview visible after swap")
    eq(nsT.db.hud.mode, "compact", "style preview leaves the HUD alone")
    envT.HIVEFarmTour.closeBtn:Click()
    eq(nsT.db.hud.mode, "compact", "Close discards the preview")
    nsT.Tour.Show()
    eq(nsT.Tour.GetSelectedMode(), "compact", "tour reopens with the active style")
    nsT.Tour.SelectMode("micro")

    -- Click Show HUD -> closes Tour and shows HUD in chosen micro mode
    envT.HIVEFarmTour.showHudBtn:Click()
    eq(nsT.Tour.IsShown(), false, "Tour closes on Show HUD")
    eq(nsT.db.hud.shown, true, "HUD shown after Tour Show HUD")
    eq(nsT.db.hud.mode, "micro", "HUD opens in user-selected micro mode")
end)

-- 24. High-quality chat & minimap tooltip brand logo + consistent full-color WoW icons
--     with keylines on Open (e.g. clams), Drop Junk and Vendor Sell buttons
test("chat/tooltip brand logo and consistent full-color action icons (Open, Junk, Vendor Sell)", function()
    local env, ns = boot({ locale = "deDE", now = 1700000000, enchanter = false })
    ns.HUD.SetShown(true)

    -- (a) High-quality 64px chat logo in ns.Print prefix and Minimap tooltip header
    ns.Print("Testnachricht")
    local lastChat = env.state.chat[#env.state.chat] or ""
    assert(lastChat:find("|TInterface\\AddOns\\HIVEFarm\\Media\\Brand\\icon-64:0:0:0:-1|t ", 1, true),
        "ns.Print prepends high-quality icon-64 chat texture")
    assert(lastChat:find("HIVE", 1, true) and lastChat:find("Farm", 1, true) and lastChat:find("·", 1, true),
        "ns.Print keeps HIVE Farm brand prefix")

    local mmBtn = env.HIVEFarmMinimapButton
    assert(mmBtn ~= nil, "minimap button exists")
    mmBtn._scripts.OnEnter(mmBtn)
    assert(env.GameTooltip.lines[1] and env.GameTooltip.lines[1]:find("Brand\\icon-64:14:14:0:0|t HIVE Farm", 1, true),
        "minimap tooltip header includes high-quality brand logo")

    -- (b) Open-container HUD button (clams): uses real item icon + 1px keyline, never monochrome vector
    local clamLink = "|cffffffff|Hitem:7973::::::::60:::::::|h[Großmaulmuschel]|h|r"
    local mysteryLink = "|cffffffff|Hitem:7974::::::::60:::::::|h[Geheimnisvolle Kiste]|h|r"
    local junkLink = "|cff9d9d9d|Hitem:9999::::::::60:::::::|h[Zerbrochener Reißzahn]|h|r"
    env.state.items[7973] = { id = 7973, name = "Großmaulmuschel", link = clamLink, quality = 1, icon = 134433, sellPrice = 50, bindType = 0, classID = 15 }
    env.state.items[7974] = { id = 7974, name = "Geheimnisvolle Kiste", link = mysteryLink, quality = 1, icon = 134400, sellPrice = 0, bindType = 0, classID = 15 }
    env.state.items[9999] = { id = 9999, name = "Zerbrochener Reißzahn", link = junkLink, quality = 0, icon = 133723, sellPrice = 2150, bindType = 0, classID = 15 }

    env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    ns.Tracker.StartSession()
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. clamLink .. " x2.")
    env.state.bags[0].items[1] = { itemID = 7973, stackCount = 2, hyperlink = clamLink, hasLoot = true, iconFileID = 134433 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    ns.HUD.Refresh()

    local openBtn = env.HIVEFarmHUDDisenchantBtn
    eq(openBtn:IsShown(), true, "open button shown for clams")
    eq(openBtn.spellIco:IsShown(), true, "open button shows full-color Blizzard icon texture")
    eq(openBtn.icoKeyline:IsShown(), true, "open button shows 1px keyline behind icon")
    eq(openBtn.vecIco:IsShown(), false, "open button hides monochrome vector icon")
    eq(openBtn.spellIco._texture, 134433, "open button uses actual clam item icon (134433)")
    eq(openBtn.spellIco._vertexColor[1], 1, "open button item icon is untinted (r=1)")
    eq(openBtn.spellIco._vertexColor[2], 1, "open button item icon is untinted (g=1)")
    eq(openBtn.spellIco._vertexColor[3], 1, "open button item icon is untinted (b=1)")

    -- Open fallback when item icon is missing / 134400 question mark -> INV_Box_01 (never 134400)
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. mysteryLink .. ".")
    env.state.bags[0].items[1] = { itemID = 7974, stackCount = 1, hyperlink = mysteryLink, hasLoot = true }
    env.FireEvent("BAG_UPDATE_DELAYED")
    ns.HUD.Refresh()
    eq(openBtn.spellIco._texture, "Interface\\Icons\\INV_Box_01", "open button falls back to full-color INV_Box_01 instead of 134400")

    -- (c) Drop-Junk HUD button: uses real full-color item icon + keyline on separate texture from vector ico
    for s = 1, 14 do
        env.state.bags[0].items[s] = { itemID = 9999, stackCount = 1, hyperlink = junkLink, iconFileID = 133723 }
    end
    env.FireEvent("BAG_UPDATE_DELAYED")
    ns.HUD.Refresh()
    local compactBox = env.HIVEFarmHUD._children[1]
    local junkBtn = compactBox.junkBtn
    eq(junkBtn:IsShown(), true, "drop-junk button shown when <= 2 bag slots free")
    assert(junkBtn.itemIco ~= junkBtn.ico, "junk button keeps Blizzard icon texture separate from TRILINEAR vector texture")
    eq(junkBtn.itemIco:IsShown(), true, "junk button shows full-color item icon")
    eq(junkBtn.itemIco.keyline:IsShown(), true, "junk button shows 1px keyline behind item icon")
    eq(junkBtn.ico:IsShown(), false, "junk button hides monochrome vector icon")
    eq(junkBtn.itemIco._texture, 133723, "junk button uses cheapest gray item's own icon")

    -- (d) Vendor-Sell button above MerchantFrame: calm flat obsidian strip with keyline, single full-color WoW coin icon (zero double icons / heavy topbar)
    env.FireEvent("MERCHANT_SHOW")
    local merchBtn = env.HIVEFarmMerchantSellBtn
    eq(merchBtn:IsShown(), true, "merchant sell button shown")
    eq(merchBtn.brand, nil, "merchant button avoids double branding icon next to coin icon")
    eq(merchBtn.accent, nil, "merchant button stays calm and flat without heavy topbar accent")
    assert(merchBtn.border ~= nil and merchBtn.keyline ~= nil, "merchant button has clean outer keyline and border")
    eq(merchBtn.ico._texture, "Interface\\Icons\\INV_Misc_Coin_01", "merchant button uses full-color INV_Misc_Coin_01 icon")
    assert(merchBtn.ico.keyline ~= nil, "merchant button coin icon has 1px keyline")
    eq(merchBtn.ico._vertexColor[1], 1, "merchant coin icon is untinted (r=1)")
    eq(merchBtn.ico._vertexColor[2], 1, "merchant coin icon is untinted (g=1)")
    eq(merchBtn.ico._vertexColor[3], 1, "merchant coin icon is untinted (b=1)")
end)

-- 25. Confirmed-AH vendor sell for recipes (classID 9, incl. rare <= 3 & near-vendor margin) & white Misc->Junk
test("A fresh quote can clear farmed recipes, miscellaneous items and trade goods for sale", function()
    local env, ns = boot({ locale = "deDE", enchanter = false })
    local cheapRecipe      = "|cff1eff00|Hitem:40001::::::::60:::::::|h[Muster: Billige Stiefel]|h|r"
    local noAHRecipe       = "|cff1eff00|Hitem:40002::::::::60:::::::|h[Formel: Kreuzfahrer]|h|r"
    local staleRecipe      = "|cff1eff00|Hitem:40003::::::::60:::::::|h[Bauplan: Veralteter Helm]|h|r"
    local rareCheapRecipe  = "|cff0070dd|Hitem:40004::::::::60:::::::|h[Muster: Stulpen des Schleicherleders]|h|r"
    local bopRecipe        = "|cff1eff00|Hitem:40005::::::::60:::::::|h[Muster: BoP-Umhang]|h|r"
    local miscJunk         = "|cffffffff|Hitem:40006::::::::60:::::::|h[Weißer Tierzahn]|h|r"
    local miscOther        = "|cffffffff|Hitem:40007::::::::60:::::::|h[Rotes Bijou]|h|r"
    local cheapTrade       = "|cffffffff|Hitem:40008::::::::60:::::::|h[Billiger Stoff]|h|r"
    local rareValRecipe    = "|cff0070dd|Hitem:40009::::::::60:::::::|h[Rezept: Teures Elixier]|h|r"
    local nearMarginRecipe = "|cff1eff00|Hitem:40010::::::::60:::::::|h[Muster: Knappe Marge]|h|r"

    env.state.items[40001] = { id = 40001, name = "Muster: Billige Stiefel", link = cheapRecipe, quality = 2, icon = 134939, sellPrice = 2500, bindType = 0, classID = 9, subClassID = 0 }
    env.state.items[40002] = { id = 40002, name = "Formel: Kreuzfahrer", link = noAHRecipe, quality = 2, icon = 134939, sellPrice = 2500, bindType = 0, classID = 9, subClassID = 0 }
    env.state.items[40003] = { id = 40003, name = "Bauplan: Veralteter Helm", link = staleRecipe, quality = 2, icon = 134939, sellPrice = 2500, bindType = 0, classID = 9, subClassID = 0 }
    env.state.items[40004] = { id = 40004, name = "Muster: Stulpen des Schleicherleders", link = rareCheapRecipe, quality = 3, icon = 134939, sellPrice = 4000, bindType = 0, classID = 9, subClassID = 0 }
    env.state.items[40005] = { id = 40005, name = "Muster: BoP-Umhang", link = bopRecipe, quality = 2, icon = 134939, sellPrice = 2500, bindType = 1, classID = 9, subClassID = 0 }
    env.state.items[40006] = { id = 40006, name = "Weißer Tierzahn", link = miscJunk, quality = 1, icon = 133723, sellPrice = 1200, bindType = 0, classID = 15, subClassID = 0 }
    env.state.items[40007] = { id = 40007, name = "Rotes Bijou", link = miscOther, quality = 1, icon = 134134, sellPrice = 1200, bindType = 0, classID = 15, subClassID = 4 }
    env.state.items[40008] = { id = 40008, name = "Billiger Stoff", link = cheapTrade, quality = 1, icon = 132903, sellPrice = 1200, bindType = 0, classID = 7, subClassID = 5 }
    env.state.items[40009] = { id = 40009, name = "Rezept: Teures Elixier", link = rareValRecipe, quality = 3, icon = 134939, sellPrice = 4000, bindType = 0, classID = 9, subClassID = 0 }
    env.state.items[40010] = { id = 40010, name = "Muster: Knappe Marge", link = nearMarginRecipe, quality = 2, icon = 134939, sellPrice = 4000, bindType = 0, classID = 9, subClassID = 0 }

    local ahPrices = {
        [cheapRecipe]      = { price = 2400, age = 0 },  -- fresh AH < vendor (25s) -> confirmed vendor
        [noAHRecipe]       = nil,                        -- NO AH listing -> MUST stay protected!
        [staleRecipe]      = { price = 2000, age = 5 },  -- old scan already below vendor -> vendor
        [rareCheapRecipe]  = { price = 4025, age = 0 },  -- blue recipe 40s 25c vs 40s vendor (+0.6%) -> confirmed vendor!
        [miscJunk]         = { price = 1200, age = 0 },  -- fresh AH == vendor -> confirmed vendor
        [miscOther]        = { price = 1000, age = 0 },  -- Below vendor, a fresh quote for this drop
        [cheapTrade]       = { price = 1000, age = 0 },  -- Below vendor, a fresh quote for this drop
        [rareValRecipe]    = { price = 50000, age = 0 }, -- valuable blue recipe (5g vs 40s) -> MUST stay protected!
        [nearMarginRecipe] = { price = 4350, age = 0 },  -- fresh AH 43s 50c (41s 33c net = +3.3% < 5%) -> confirmed vendor
    }
    env.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemLink = function(_, l) return ahPrices[l] and ahPrices[l].price or nil end,
        GetAuctionAgeByItemLink = function(_, l) return ahPrices[l] and ahPrices[l].age or 0 end,
    } } }
    ns.Prices.OnAddonLoaded("Auctionator")
    ns.Prices.InvalidateCache()

    env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    ns.Tracker.StartSession()

    local allLinks = {
        { 40001, cheapRecipe,      false },
        { 40002, noAHRecipe,       false },
        { 40003, staleRecipe,      false },
        { 40004, rareCheapRecipe,  false },
        { 40005, bopRecipe,        true  },
        { 40006, miscJunk,         false },
        { 40007, miscOther,        false },
        { 40008, cheapTrade,       false },
        { 40009, rareValRecipe,    false },
        { 40010, nearMarginRecipe, false },
    }
    for i = 1, #allLinks do
        local rec = allLinks[i]
        env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. rec[2] .. ".")
        env.state.bags[0].items[i] = { itemID = rec[1], stackCount = 1, hyperlink = rec[2], isBound = rec[3] }
    end
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("MERCHANT_SHOW")

    local cands, totalVal = ns.BagActions.GetMerchantQueue()
    eq(#cands, 8, "low-priced drops and the soulbound recipe qualify")
    eq(totalVal, 19100, "eight qualifying stacks pay 1g 91s")
    local ids = {}
    for i = 1, #cands do ids[cands[i].id] = true end
    eq(ids[40001], true, "cheap green recipe with fresh AH <= vendor included")
    eq(ids[40004], true, "rare blue recipe 40s 25c vs 40s vendor included")
    eq(ids[40006], true, "white Misc->Junk with fresh AH <= vendor included")
    eq(ids[40010], true, "near-vendor margin recipe (+3.3% / +1s 33c net) included")
    eq(ids[40002], nil, "unlisted recipe protected")
    eq(ids[40003], true, "recipe with an old AH price below vendor included")
    eq(ids[40005], true, "BoP recipe needs no auction price")
    eq(ids[40007], true, "confirmed below-vendor misc item included")
    eq(ids[40008], true, "confirmed below-vendor trade goods included")
    eq(ids[40009], nil, "valuable blue recipe (5g) protected")

    -- Verify merchant tooltip header includes HIVE Farm icon-64 prefix
    env.HIVEFarmMerchantSellBtn._scripts.OnEnter(env.HIVEFarmMerchantSellBtn)
    assert(env.GameTooltip.lines[1]:find("Media\\Brand\\icon%-64", 1) ~= nil, "merchant tooltip header includes HIVE Farm icon-64")
end)

-- 26. Actual reset confirmations, fast swaps, /reload and ordinary relogs.
test("confirmed group logout-reset saves PB and starts one new visit while reload and solo relog resume", function()
    local function confirmOnAlt(db, now)
        local alt, n = boot({ charName = "ResetAlt", savedDB = db, now = now, skipWorld = true })
        alt.state.inGroup, alt.state.isLeader = true, true
        alt.FireEvent("PLAYER_ENTERING_WORLD")
        alt.FireEvent("CHAT_MSG_SYSTEM", alt.INSTANCE_RESET_SUCCESS:format("Maraudon"))
        alt.FireEvent("PLAYER_LOGOUT")
        return n.db
    end
    local env, ns = boot({ now = 1700000000, locale = "enUS" })
    env.state.inGroup = true
    env.state.isLeader = false
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 349
    env.state.instanceName = "Maraudon"
    ns.Tracker.StartSession()
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("PLAYER_REGEN_DISABLED") -- dirty + lockout 1/5
    env.state.now = 1700000720 -- 12:00 run
    eq(select(2, ns.Lockouts.GetSlots()), 1, "1 lockout slot before friend reset")

    -- (a) A witnessed reset persists even if the group roster is late on login.
    env.FireEvent("PLAYER_LOGOUT")
    local reset = confirmOnAlt(env.HIVEFarmDB, 1700000730)
    local env2, ns2 = stub.LoadAddon(addonDir, { now = 1700000740, savedDB = reset, locale = "enUS" })
    env2.state.inGroup = false
    env2.state.inInstance = true
    env2.state.instanceType = "party"
    env2.state.instanceID = 349
    env2.state.instanceName = "Maraudon"
    env2.FireEvent("ADDON_LOADED", "HIVEFarm")
    env2.FireEvent("PLAYER_LOGIN")
    env2.FireEvent("PLAYER_ENTERING_WORLD")

    local bests = ns2.Tracker.GetBestRuns()
    eq(#bests, 1, "Maraudon run 1 saved to bestRuns after friend logout-reset")
    eq(bests[1].bestSec, 720, "exact 720s PB recorded without 20s offline gap")
    local rs2 = ns2.Tracker.GetRunState()
    eq(rs2.active, true, "fresh run 2 started automatically")
    eq(rs2.elapsed, 0, "run 2 timer starts at 00:00")
    eq(rs2.pb, 720, "run 2 compares against 12:00 PB (no longer First run)")

    -- First pull of run 2 cleanly records lockout slot 2/5
    env2.state.inGroup = true
    env2.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, ns2.Lockouts.GetSlots()), 2, "run 2 after inside friend-reset records lockout 2/5")

    -- (b) Fast 5s friend reset with PLAYER_CAMPING event -> saves faster 600s PB!
    env2.state.now = 1700001340 -- +600s (10:00)
    env2.FireEvent("PLAYER_CAMPING")
    env2.FireEvent("PLAYER_LOGOUT")
    reset = confirmOnAlt(env2.HIVEFarmDB, 1700001342)
    local env3, ns3 = stub.LoadAddon(addonDir, { now = 1700001345, savedDB = reset, locale = "enUS" })
    env3.state.inGroup = true
    env3.state.inInstance = true
    env3.state.instanceType = "party"
    env3.state.instanceID = 349
    env3.state.instanceName = "Maraudon"
    env3.FireEvent("ADDON_LOADED", "HIVEFarm")
    env3.FireEvent("PLAYER_LOGIN")
    env3.FireEvent("PLAYER_ENTERING_WORLD")
    eq(ns3.Tracker.GetBestRuns()[1].bestSec, 600, "fast 5s PLAYER_CAMPING friend reset saves 600s new PB")
    eq(ns3.Tracker.GetBestRuns()[1].count, 2, "2 Maraudon runs recorded")
    env3.FireEvent("PLAYER_REGEN_DISABLED")
    eq(select(2, ns3.Lockouts.GetSlots()), 3, "run 3 records lockout 3/5")

    -- (c) Explicit /reload (C_UI.Reload) in group even with slow 15s loading screen MUST preserve run & lockouts!
    env3.state.now = 1700001500 -- +155s into run 3
    env3.C_UI.Reload()
    env3.FireEvent("PLAYER_LOGOUT")
    local env4, ns4 = stub.LoadAddon(addonDir, { now = 1700001515, savedDB = env3.HIVEFarmDB, locale = "enUS" })
    env4.state.inGroup = true
    env4.state.inInstance = true
    env4.state.instanceType = "party"
    env4.state.instanceID = 349
    env4.state.instanceName = "Maraudon"
    env4.FireEvent("ADDON_LOADED", "HIVEFarm")
    env4.FireEvent("PLAYER_LOGIN")
    env4.FireEvent("PLAYER_ENTERING_WORLD")
    env4.FireEvent("PLAYER_REGEN_DISABLED")
    eq(ns4.Tracker.GetBestRuns()[1].count, 2, "/reload in group does NOT falsely finish run")
    eq(ns4.Tracker.GetRunState().elapsed, 155, "/reload preserves run 3 elapsed time")
    eq(select(2, ns4.Lockouts.GetSlots()), 3, "/reload in group burns NO duplicate lockout")

    -- (d) Solo relog (not in group) for 30s inside instance MUST preserve run & lockouts!
    env4.state.inGroup = false
    env4.state.now = 1700001600 -- +85s -> 240s into run 3
    env4.FireEvent("PLAYER_CAMPING")
    env4.FireEvent("PLAYER_LOGOUT")
    local env5, ns5 = stub.LoadAddon(addonDir, { now = 1700001630, savedDB = env4.HIVEFarmDB, locale = "enUS" })
    env5.state.inGroup = false
    env5.state.inInstance = true
    env5.state.instanceType = "party"
    env5.state.instanceID = 349
    env5.state.instanceName = "Maraudon"
    env5.FireEvent("ADDON_LOADED", "HIVEFarm")
    env5.FireEvent("PLAYER_LOGIN")
    env5.FireEvent("PLAYER_ENTERING_WORLD")
    env5.FireEvent("PLAYER_REGEN_DISABLED")
    eq(ns5.Tracker.GetBestRuns()[1].count, 2, "solo relog inside instance does NOT falsely finish run")
    eq(ns5.Tracker.GetRunState().elapsed, 240, "solo relog preserves run 3 elapsed time")
    eq(select(2, ns5.Lockouts.GetSlots()), 3, "solo relog burns NO duplicate lockout")
end)

-- 27. Visual tuning pass invariants: DE/EN formatting, UI.MoneyColor, UI.Switch,
--     Toast ATR-DE source, /hf status, Minimap dot & OnLeave alpha, Window contextual dimming
test("visual tuning pass: locale formatting, MoneyColor, Toast DE source, /hf status, Minimap dot & settings dimming", function()
    -- (a) Localized thousands + millions separators & FormatDelta edge cases
    local envDE, nsDE = boot({ locale = "deDE", now = 1700000000 })
    eq(nsDE.FormatGold(12345678900, true), "1.234.567g", "deDE millions grouping")
    eq(nsDE.FormatGPH(12345678900), "1.234.568g", "deDE millions GPH grouping")
    eq(nsDE.FormatDelta(0), "0:00", "FormatDelta(0) has no sign")
    eq(nsDE.FormatDelta(-3912), "-1:05:12", "FormatDelta >= 1h formats H:MM:SS")
    eq(nsDE.FormatDelta(3665), "+1:01:05", "FormatDelta positive >= 1h")
    eq(nsDE.FormatDurationShort(33), "0:33", "FormatDurationShort omits leading zero")
    eq(nsDE.FormatDurationShort(3912), "1:05:12", "FormatDurationShort >= 1h")

    local _, nsEN = boot({ locale = "enUS", now = 1700000000 })
    eq(nsEN.FormatGPH(12345678), "1,235g", "enUS thousands separator")
    eq(nsEN.FormatGold(12345678900, true), "1,234,567g", "enUS millions grouping")

    -- (b) UI.MoneyColor 4-tier WoW currency hierarchy (copper / silver / gold) + live HUD split verification
    eq(nsDE.UI.MoneyColor(0, false), nsDE.UI.COLOR.text3, "0c stays muted text3")
    eq(nsDE.UI.MoneyColor(45, false), nsDE.UI.COLOR.copper, "45c uses warm copper")
    eq(nsDE.UI.MoneyColor(99, false), nsDE.UI.COLOR.copper, "99c uses warm copper")
    eq(nsDE.UI.MoneyColor(100, false), nsDE.UI.COLOR.silver, "1s uses crisp silver")
    eq(nsDE.UI.MoneyColor(1100, false), nsDE.UI.COLOR.silver, "11s uses crisp silver (never gold)")
    eq(nsDE.UI.MoneyColor(9999, false), nsDE.UI.COLOR.silver, "99s 99c uses crisp silver")
    eq(nsDE.UI.MoneyColor(10000, false), nsDE.UI.COLOR.goldCoin, ">= 1g row uses goldCoin")
    eq(nsDE.UI.MoneyColor(10000, true), nsDE.UI.COLOR.gold, ">= 1g hero uses bright gold")

    -- (c) Big-Drop Toast stays calm & clean (no AH-value suffix clutter) and shows sample/drop cleanly
    nsDE.HUD.ShowDropAlert({
        name = nsDE.L.BIG_DROP_SAMPLE, quality = 4, icon = "Interface\\Icons\\INV_Sword_19", qty = 1,
        totalValue = 4150000, source = "ATR",
    })
    eq(envDE.HIVEFarmDropToast:IsShown(), true, "toast shown for big drop")
    eq(envDE.HIVEFarmDropToast.name:GetText(), "Schicksal", "deDE big drop sample uses Destiny (Schicksal)")
    eq(envDE.HIVEFarmDropToast.val:GetText(), "415g", "big drop toast formats realistic ~400g value")
    if envDE.HIVEFarmDropToast.anim then envDE.HIVEFarmDropToast.anim:Finish() else envDE.HIVEFarmDropToast:Hide() end

    -- (d) /hf status outputs single-line live summary with real gross/net values
    nsDE.Tracker.StartSession()
    envDE.state.now = envDE.state.now + 120
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. envDE.GOLD_AMOUNT:format(12) .. ".")
    local chatBefore = #envDE.state.chat
    nsDE.HandleSlash("status")
    eq(#envDE.state.chat, chatBefore + 1, "/hf status prints exactly one chat line")
    local statusLine = envDE.state.chat[#envDE.state.chat]
    assert(statusLine:find("Aktiv", 1, true), "/hf status includes running state")
    assert(statusLine:find("12g", 1, true), "/hf status includes actual session total")

    -- (e) Minimap live status dot tracks running / paused / ready, standalone round medallion, & collector Fit() mode
    local mm = envDE.HIVEFarmMinimapButton
    eq(mm:GetWidth(), 36, "minimap button uses HIVE-standard 36x36 standalone size")
    eq(mm.plate:IsShown(), true, "standalone minimap button shows round plate")
    eq(mm.ring:IsShown(), true, "standalone minimap button shows smooth ring")
    local function checkFit(texture, inset)
        eq(mm.icon._texture, texture)
        local a, x, y = mm.icon:GetPoint(1)
        local b, u, v = mm.icon:GetPoint(2)
        eq(a, "TOPLEFT")
        eq(x, inset)
        eq(y, -inset)
        eq(b, "BOTTOMRIGHT")
        eq(u, -inset)
        eq(v, inset)
        eq(table.concat(mm.icon._texCoord, ","), "0,1,0,1")
    end
    checkFit(nsDE.Media.ICON_ROUND, 2)
    eq(mm.hoverGlow._texture, nsDE.Media.CIRCLE, "standalone minimap hover highlight is circular (not square)")
    eq(mm.statusDot:IsShown(), true, "minimap status dot shown while running")
    nsDE.Tracker.TogglePause()
    eq(mm.statusDot:IsShown(), true, "minimap status dot stays shown (amber) while paused")
    nsDE.Tracker.ResetSession(false)
    eq(mm.statusDot:IsShown(), false, "minimap status dot hidden when ready")
    mm._scripts.OnEnter(mm)
    eq(mm.ring._vertexColor[1], nsDE.UI.COLOR.ember[1], "standalone minimap hover highlights ring cleanly")
    eq(mm.hoverGlow:IsShown(), true, "standalone minimap hoverGlow shown on OnEnter")
    mm._scripts.OnLeave(mm)
    eq(mm.ring._vertexColor[4], 0.92, "minimap OnLeave restores exact 0.92 ring alpha")
    eq(mm.hoverGlow:IsShown(), false, "standalone minimap hoverGlow hidden on OnLeave")
    -- Collectors use the shared 64px square mark with its own dark background.
    mm:SetSize(24, 24)
    mm:Fit()
    eq(mm.plate:IsShown(), false, "collector dock hides round plate")
    eq(mm.ring:IsShown(), false, "collector dock hides ring (zero border clash)")
    checkFit(nsDE.Media.CHAT_ICON, 1)
    eq(mm.hoverGlow._vertexColor[4], 1, "collector dock hoverGlow resets vertex alpha to 1 (no alpha multiplication bug)")
    eq(mm.hoverGlow:IsShown(), false, "collector dock hoverGlow hidden at rest")
    -- Dock status dot stays cleanly inside the 24x24 button bounds (-2, -6, well clear of the logo ear)
    local skPt = mm.statusKey._points and mm.statusKey._points[#mm.statusKey._points]
    assert(skPt and skPt[4] == -2 and skPt[5] == -6, "collector dock status dot stays cleanly inside button bounds (-2, -6)")
    -- EllesmereUI lays out the icon after resizing the button.
    mm.icon:ClearAllPoints()
    mm.icon:SetPoint("TOPLEFT", mm, "TOPLEFT", 3, -3)
    mm.icon:SetPoint("BOTTOMRIGHT", mm, "BOTTOMRIGHT", -3, 3)
    mm.icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    local texCalls = 0
    local origSetTex = nsDE.Media.SetTex
    nsDE.Media.SetTex = function(...) texCalls = texCalls + 1; return origSetTex(...) end
    mm._scripts.OnEnter(mm)
    eq(mm.hoverGlow:IsShown(), false, "collector dock hover leaves the icon plain")
    eq(mm.dockBorder, nil, "a collector shows no frame of ours, as with the other HIVE addons")
    local sawDrag = false
    for i = 1, #envDE.GameTooltip.lines do
        if tostring(envDE.GameTooltip.lines[i]):find("Ziehen", 1, true) then sawDrag = true end
    end
    eq(sawDrag, false, "collector dock tooltip omits Drag hint")
    mm._scripts.OnMouseDown(mm)
    mm._scripts.OnMouseUp(mm)
    mm._scripts.OnLeave(mm)
    mm:Hide()
    mm:Show()
    nsDE.MinimapButton.Refresh()
    eq(select(4, mm.icon:GetPoint(1)), 3, "collector owns the left inset")
    eq(select(4, mm.icon:GetPoint(2)), -3, "collector owns the right inset")
    eq(mm.icon._texCoord[1], 0.05, "collector crop survives hover, press, reopen and refresh")
    eq(mm.hoverGlow:IsShown(), false, "collector dock hoverGlow stays hidden on OnLeave")
    nsDE.Media.SetTex = origSetTex
    eq(texCalls, 0, "minimap hover/leave performs zero redundant SetTex calls")
    mm:SetSize(36, 36)
    mm._scripts.OnSizeChanged(mm, 36, 36)
    checkFit(nsDE.Media.ICON_ROUND, 2)

    -- Live HUD + Window currency-color & width-stability guards (11s silver, 45c copper, >=1g gold across Split/Total/KPIs)
    local skStandalone = mm.statusKey._points and mm.statusKey._points[#mm.statusKey._points]
    assert(skStandalone and skStandalone[4] == -3 and skStandalone[5] == -12,
        "standalone minimap status dot stays cleanly inside ring inner edge and well clear of logo (-3, -12)")

    nsDE.HUD.SetShown(true)
    nsDE.db.hud.showSplit = true
    nsDE.HUD.SetMode("micro")
    nsDE.HUD.SetMode("compact")
    nsDE.Tracker.ResetSession(false)
    nsDE.Tracker.StartSession()
    envDE.state.now = envDE.state.now + 60
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. envDE.SILVER_AMOUNT:format(11) .. ".")
    nsDE.HUD.Refresh()
    nsDE.Window.Show("session")
    nsDE.Window.Refresh()
    local compactF, microF, sessF
    for i = 1, #envDE.state.frames do
        local fr = envDE.state.frames[i]
        if fr.splitVal1 and fr.totalVal then compactF = fr end
        if fr.pipBox and fr.dotSep then microF = fr end
        if fr.kpis and fr.lootRows then sessF = fr end
    end
    assert(compactF and microF and sessF, "compact HUD, micro HUD and Session tab frames located")
    eq(compactF.splitVal1._textColor[1], nsDE.UI.COLOR.silver[1], "11s raw split renders in silver, never gold")
    eq(compactF.totalVal._textColor[1], nsDE.UI.COLOR.silver[1], "11s compact session total renders in silver, never gold")
    eq(sessF.kpis[2].val._textColor[1], nsDE.UI.COLOR.silver[1], "11s Session KPI 2 renders in silver, never gold")
    nsDE.HUD.SetMode("micro")
    nsDE.HUD.Refresh()
    eq(microF.total._textColor[1], nsDE.UI.COLOR.silver[1], "11s micro session total renders in silver, never gold")
    local microWWithoutAction = envDE.HIVEFarmHUD:GetWidth()
    -- Now add >= 1g item loot & verify gold color across Split Items, Compact Total, Micro Total & KPI 2
    envDE.state.items[7777] = { id = 7777, name = "Gold-Perle", link = "|cff0070dd|Hitem:7777::::::::60:::::::|h[Gold-Perle]|h|r", quality = 3, icon = 134120, sellPrice = 25000, bindType = 0, classID = 7 }
    envDE.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. envDE.state.items[7777].link .. ".")
    nsDE.HUD.SetShown(true)
    nsDE.db.hud.showSplit = true
    nsDE.HUD.SetMode("micro")
    nsDE.HUD.SetMode("compact")
    nsDE.HUD.Refresh()
    nsDE.Window.Refresh()
    eq(compactF.splitVal2._textColor[1], nsDE.UI.COLOR.goldCoin[1], ">= 1g items split renders in goldCoin")
    eq(compactF.totalVal._textColor[1], nsDE.UI.COLOR.goldCoin[1], ">= 1g compact session total renders in goldCoin")
    eq(sessF.kpis[2].val._textColor[1], nsDE.UI.COLOR.goldCoin[1], ">= 1g Session KPI 2 renders in goldCoin")
    nsDE.HUD.SetMode("micro")
    nsDE.HUD.Refresh()
    eq(microF.total._textColor[1], nsDE.UI.COLOR.goldCoin[1], ">= 1g micro session total renders in goldCoin")
    eq(envDE.HIVEFarmHUD:GetWidth(), microWWithoutAction, "micro bar keeps steady width across value/action updates")

    -- Compact HUD loot ticker scroll & More/Less expand across > 3 drops
    nsDE.db.hud.showLootTicker = true
    nsDE.db.hud.lootLines = 3
    nsDE.HUD.SetShown(true)
    nsDE.db.hud.showSplit = true
    nsDE.HUD.SetMode("micro")
    nsDE.HUD.SetMode("compact")
    for k = 1, 5 do
        local iid = 7800 + k
        envDE.state.items[iid] = {
            id = iid, name = "Drop #" .. k,
            link = ("|cffffffff|Hitem:%d::::::::60:::::::|h[Drop #%d]|h|r"):format(iid, k),
            quality = 1, icon = 132903, sellPrice = 2000 * k, bindType = 0, classID = 7,
        }
        envDE.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. envDE.state.items[iid].link .. ".")
    end
    nsDE.HUD.Refresh()
    eq(compactF.lootFoot:IsShown(), true, "HUD loot scroll/expand footer shows when drops exceed base rows")
    eq(compactF.lootRows[3]:IsShown(), true, "collapsed HUD loot ticker shows 3rd row")
    eq(compactF.lootRows[4], nil, "collapsed HUD builds only visible loot rows")
    local firstBeforeScroll = compactF.lootRows[1]._item and compactF.lootRows[1]._item.name
    compactF.lootBlock._scripts.OnMouseWheel(compactF.lootBlock, -1)
    local firstAfterScroll = compactF.lootRows[1]._item and compactF.lootRows[1]._item.name
    assert(firstAfterScroll ~= firstBeforeScroll, "mouse wheel scrolls compact HUD loot ticker")
    -- New drop while scrolled keeps the viewport anchored on the same item (no jump)
    envDE.state.items[7899] = {
        id = 7899, name = "Drop #New",
        link = "|cffffffff|Hitem:7899::::::::60:::::::|h[Drop #New]|h|r",
        quality = 1, icon = 132903, sellPrice = 3000, bindType = 0, classID = 7,
    }
    envDE.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. envDE.state.items[7899].link .. ".")
    nsDE.HUD.Refresh()
    eq(compactF.lootRows[1]._item and compactF.lootRows[1]._item.name, firstAfterScroll,
        "scrolled HUD loot viewport stays anchored when new drop arrives")
    compactF.lootExpandBtn._scripts.OnClick(compactF.lootExpandBtn)
    eq(compactF.lootRows[4]:IsShown(), true, "clicking More expands HUD loot ticker beyond 3 rows")
    eq(compactF.lootRows[7]:IsShown(), true, "expanded HUD loot ticker displays 7th drop")
    compactF.lootExpandBtn._scripts.OnClick(compactF.lootExpandBtn)
    eq(compactF.lootRows[4]:IsShown(), false, "clicking Less collapses HUD loot ticker back to 3 rows")

    -- >= 100g session rounding consistency: HUD split drops silver once total drops silver (40g + 76g = 116g, never > 116g)
    -- and loot quantities stay next to the name in both views
    nsDE.Tracker.ResetSession(false)
    nsDE.Tracker.StartSession()
    envDE.state.now = envDE.state.now + 60
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. envDE.GOLD_AMOUNT:format(40) .. ", " .. envDE.SILVER_AMOUNT:format(85) .. ".")
    envDE.state.items[7950] = {
        id = 7950, name = "Runenstoff",
        link = "|cffffffff|Hitem:7950::::::::60:::::::|h[Runenstoff]|h|r",
        quality = 1, icon = 132903, sellPrice = 190350, bindType = 0, classID = 7,
    }
    envDE.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. envDE.state.items[7950].link .. " x4.")
    nsDE.db.hud.showSplit = true
    nsDE.db.hud.showLootTicker = true
    nsDE.HUD.SetMode("compact")
    nsDE.HUD.Refresh()
    nsDE.Window.Show("session")
    nsDE.Window.Refresh()
    eq(compactF.totalVal:GetText(), "116g", "116g 99s compact total floors to 116g")
    eq(compactF.splitVal1:GetText(), "40g", "compact raw split matches whole-gold rounding >= 100g (40g)")
    eq(compactF.splitVal2:GetText(), "76g", "compact items split matches whole-gold rounding >= 100g (76g; 40+76 <= 116)")
    eq(compactF.lootRows[1].qty:GetText(), "×4", "compact HUD loot row keeps the count at the name, apart from the value of all")
    eq(sessF.lootRows[1].qty:GetText(), "×4", "Session window keeps the same quantity beside the name as the HUD")
    nsDE.Window.Show("stats")
    nsDE.Window.Refresh()
    local statsPageChk
    for i = 1, #envDE.state.frames do
        local f = envDE.state.frames[i]
        if f.colHeads and f.kpis then statsPageChk = f; break end
    end
    assert(statsPageChk, "Stats tab frame located")
    assert(not statsPageChk.kpis[1]:GetText():find("*", 1, true), "Stats KPI 1 value omits duplicate asterisk")
    assert(not statsPageChk.kpis[3]:GetText():find("*", 1, true), "Stats KPI 3 value omits duplicate asterisk")

    -- Clearing lifetime stats works even while a session is still paused/open (last spot clears cleanly and stays gone on ResetSession),
    -- and removing an individual spot removes only that spot from both committed lifetime and open session
    nsDE.Tracker.PauseSession()
    local stBeforeSingle = nsDE.Tracker.GetLifetimeStats()
    assert(#stBeforeSingle.zones >= 1, "paused session contributes spot to lifetime stats")
    local targetSpotKey = stBeforeSingle.zones[1].key
    eq(nsDE.Tracker.RemoveLifetimeZone(targetSpotKey), true, "RemoveLifetimeZone removes individual open-session spot")
    local stAfterSingle = nsDE.Tracker.GetLifetimeStats()
    local stillPresent = false
    for i = 1, #stAfterSingle.zones do
        if stAfterSingle.zones[i].key == targetSpotKey then stillPresent = true end
    end
    eq(stillPresent, false, "removed spot immediately disappears from lifetime stats even while session is paused")
    nsDE.Tracker.StartSession()
    envDE.state.now = envDE.state.now + 30
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. envDE.GOLD_AMOUNT:format(5) .. ".")
    nsDE.Tracker.PauseSession()
    assert(#nsDE.Tracker.GetLifetimeStats().zones >= 1, "subsequent loot after spot removal tracks fresh earnings")
    nsDE.Tracker.ResetLifetime()
    local stAfterClearAll = nsDE.Tracker.GetLifetimeStats()
    eq(#stAfterClearAll.zones, 0, "ResetLifetime clears even the last spot from an open/paused session")
    eq(stAfterClearAll.total, 0, "ResetLifetime zeroes lifetime total immediately")
    eq(stAfterClearAll.elapsed, 0, "ResetLifetime zeroes lifetime elapsed immediately")
    nsDE.Tracker.ResetSession(false)
    eq(#nsDE.Tracker.GetLifetimeStats().zones, 0, "cleared open-session earnings do NOT reappear after ResetSession")

    -- Micro bar cap (312px) clamps extreme GPH + goal readout cleanly without overflowing
    nsDE.Tracker.StartSession()
    envDE.state.now = envDE.state.now + 60
    nsDE.db.hud.goldGoal = 50000
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. envDE.GOLD_AMOUNT:format(12345) .. ".")
    nsDE.HUD.SetMode("micro")
    nsDE.HUD.Refresh()
    assert(envDE.HIVEFarmHUD:GetWidth() <= 312, "micro bar stays capped at <= 312px even on huge GPH + gold goal")
    assert((microF.total:GetWidth() or 0) > 0, "capped micro bar explicitly clamps f.total width against right icons")
    assert(not microF.total:GetText():find("/", 1, true), "long gold goals never show a truncated denominator")
    eq(microF.total._wordWrap, false, "micro f.total disables word wrap so cap clamping never wraps onto 2 lines")
    eq(microF.bagFs._wordWrap, false, "micro f.bagFs disables word wrap so cap clamping never wraps onto 2 lines")
    nsDE.db.hud.goldGoal = 0
    nsDE.Tracker.ResetSession(false)

    -- (f) Window live status pill + Session KPI sublines + HUD/Prices contextual dimming
    nsDE.Tracker.StartSession()
    envDE.state.now = envDE.state.now + 120
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert " .. envDE.GOLD_AMOUNT:format(15) .. ".")
    nsDE.Window.Show("session")
    eq(envDE.HIVEFarmWindow.statusPill:IsShown(), false, "window topbar live status pill hidden on Session tab (no duplicate KPI)")
    nsDE.Window.Show("stats")
    eq(envDE.HIVEFarmWindow.statusPill:IsShown(), true, "window topbar live status pill shown on non-Session tabs")
    assert(envDE.HIVEFarmWindow.statusPill.fs:GetText():find("Live · ", 1, true), "window status pill clearly prefixes Live ·")
    nsDE.Window.Show("session")
    local sessPage
    for i = 1, #envDE.state.frames do
        local f = envDE.state.frames[i]
        if f.lootRows and f.slotRows then sessPage = f; break end
    end
    eq(sessPage.kpis[2].sub:GetText(), "Sicher 15g 00s", "Session value retains the safe amount")
    eq(sessPage.kpis[3].lbl:GetText(), "ERHALTEN", "Received has its own column")
    eq(sessPage.kpis[3]:GetText(), "15g 00s", "All the looted gold has been received")
    eq(sessPage.kpis[3].sub:GetText(), nsDE.L.KPI_RECEIVED_SUB, "Received shows short coins + sold label")
    assert(sessPage.kpis[4].sub:GetText() == nsDE.L.STATUS_ACTIVE, "Session KPI 4 shows Active status")

    nsDE.Window.Show("hud")
    local hudPage
    for i = 1, #envDE.state.frames do
        local f = envDE.state.frames[i]
        if f.tFrame and f.partToggles then hudPage = f; break end
    end
    nsDE.HUD.SetMode("micro")
    nsDE.Window.Refresh()
    eq(hudPage.tLoot:IsShown(), false, "Loot ticker hidden in Micro mode")
    eq(hudPage.partToggles[2]:IsShown(), false, "Split toggle hidden in Micro mode")
    nsDE.db.hud.frameless = true
    nsDE.Window.Refresh()
    eq(hudPage.alphaSl:IsShown(), false, "Opacity slider hidden in Frameless mode")

    nsDE.Window.Show("prices")
    local pricesPage
    for i = 1, #envDE.state.frames do
        local f = envDE.state.frames[i]
        if f.srcRows and f.tsmSeg then pricesPage = f; break end
    end
    eq(pricesPage.tsmSeg:IsShown(), false, "no TSM choice without TSM")

    -- (g) Regression guard: ZERO unescaped WoW pipe escapes in ALL EN & deDE locale strings + /hf help
    local function assertSafePipes(str, label)
        if type(str) ~= "string" then return end
        local stripped = str:gsub("||", ""):gsub("|cff%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", "")
        assert(not stripped:find("|", 1, true), "unescaped WoW pipe in " .. label .. ": " .. str)
    end
    for k, v in pairs(nsDE.L) do assertSafePipes(v, "deDE." .. tostring(k)) end
    for k, v in pairs(nsEN.L) do assertSafePipes(v, "enUS." .. tostring(k)) end
    local helpBefore = #envDE.state.chat
    nsDE.HandleSlash("help")
    assert(#envDE.state.chat >= helpBefore + 4, "/hf help prints grouped command summary")
    for i = helpBefore + 1, #envDE.state.chat do
        assertSafePipes(envDE.state.chat[i], "chat /hf help line " .. i)
    end

    -- (h) Unified /h unit & RegisterStateDriver not re-invoked on repeated HUD refreshes
    eq(nsDE.L.GPH_SUFFIX, "/h", "deDE uses unified /h unit")
    eq(nsEN.L.GPH_SUFFIX, "/h", "enUS uses unified /h unit")
    eq(nsDE.L.STATS_TIME, "Gesamtzeit", "deDE Stats tab distinguishes Gesamtzeit from Session Aktive Zeit")
    local envReg, nsReg = boot({ locale = "deDE", now = 1700000000, enchanter = true })
    local regCalls = 0
    local origReg = envReg.RegisterStateDriver
    envReg.RegisterStateDriver = function(...)
        regCalls = regCalls + 1
        return origReg(...)
    end
    local clamLink = "|cffffffff|Hitem:7973::::::::60:::::::|h[Großmaulmuschel]|h|r"
    envReg.state.items[7973] = { id = 7973, name = "Großmaulmuschel", link = clamLink, quality = 1, icon = 134433, sellPrice = 50, bindType = 0, classID = 15 }
    envReg.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    nsReg.HUD.SetShown(true)
    nsReg.Tracker.StartSession()
    envReg.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. clamLink .. ".")
    envReg.state.bags[0].items[1] = { itemID = 7973, stackCount = 1, hyperlink = clamLink, hasLoot = true, iconFileID = 134433 }
    envReg.FireEvent("BAG_UPDATE_DELAYED")
    local afterFirst = regCalls
    eq(afterFirst, 1, "RegisterStateDriver invoked once on initial overlay arm")
    nsReg.HUD.Refresh()
    nsReg.HUD.Refresh()
    eq(regCalls, afterFirst, "RegisterStateDriver NOT redundantly re-invoked on subsequent refreshes")
    eq(envReg.HIVEFarmHUDDisenchantBtn.valFs:IsShown(), false, "Open action hides valFs (uses dimmed count column)")
    eq(envReg.HIVEFarmHUDDisenchantBtn.countFs:IsShown(), true, "Open action displays dimmed countFs")
    eq(envReg.HIVEFarmHUDDisenchantBtn.countFs:GetText(), "1×", "Open action countFs renders uniform N× count")
end)

-- 28. Merchant tooltip full-batch BoP transparency & Stats KPI arithmetic alignment
test("Merchant tooltip marks rare BoP pieces and Stats KPIs keep exact arithmetic alignment", function()
    local env, ns = boot({ locale = "deDE", now = 1700000000, enchanter = false })
    local bopBlue = "|cff0070dd|Hitem:50001::::::::60:::::::|h[Klinge des Bosses]|h|r"
    local grayItem = "|cff9d9d9d|Hitem:50002::::::::60:::::::|h[Alter Knochen]|h|r"
    env.state.items[50001] = { id = 50001, name = "Klinge des Bosses", link = bopBlue, quality = 3, icon = 135324, sellPrice = 32000, bindType = 1, classID = 2 }
    env.state.items[50002] = { id = 50002, name = "Alter Knochen", link = grayItem, quality = 0, icon = 133723, sellPrice = 500, bindType = 0, classID = 15 }
    env.Auctionator = { API = { v1 = {
        GetDisenchantPriceByItemLink = function(_, l) if l == bopBlue then return 50000 end end,
    } } }
    ns.db.prices.bopUseDisenchant = true
    env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    ns.Tracker.StartSession()
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. bopBlue .. ".")
    for s = 1, 11 do
        env.state.bags[0].items[s] = { itemID = 50002, stackCount = 1, hyperlink = grayItem }
    end
    env.state.bags[0].items[12] = { itemID = 50001, stackCount = 1, hyperlink = bopBlue, isBound = true }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("MERCHANT_SHOW")
    env.HIVEFarmMerchantSellBtn._scripts.OnEnter(env.HIVEFarmMerchantSellBtn)
    local foundBoPTag, foundBoPWarn = false, false
    for i = 1, #env.GameTooltip.lines do
        local line = tostring(env.GameTooltip.lines[i])
        if line:find("Klinge des Bosses", 1, true) and line:find("(BoP)", 1, true) then
            foundBoPTag = true
        end
        if line:find("wertvolles gebundenes Teil", 1, true) then
            foundBoPWarn = true
        end
    end
    assert(foundBoPTag, "Merchant tooltip lists 12th batch item with explicit (BoP) marker (never hidden behind +2 more)")
    assert(foundBoPWarn, "Merchant tooltip warns clearly when rare BoP gear is in the sell batch")

    -- Stats KPI arithmetic alignment: 68g 53s safe + 117g 51s AH/DE = 186g 04s total (never truncated to 117g + 68g 53s = 186g)
    ns.Tracker.ResetSession(false)
    ns.Tracker.ResetLifetime()
    ns.db.lifetime = {
        elapsed = 3600,
        rawCopper = 385300,
        vendorCopper = 300000,
        ahEstCopper = 1175100,
        zones = {
            ["inst:Stratholme"] = {
                name = "Stratholme", isInstance = true,
                rawCopper = 385300, vendorCopper = 300000, ahEstCopper = 1175100,
                elapsed = 3600, runs = 1,
            },
        },
    }
    ns.Window.Show("stats")
    local statsPage
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f.clearBtn and f.kpis and f.rows then statsPage = f; break end
    end
    eq(statsPage.kpis[1]:GetText(), "186g 04s", "Stats Total KPI keeps silver precision below 1000g")
    eq(statsPage.kpis[2]:GetText(), "68g 53s", "Stats Safe KPI matches Total precision")
    eq(statsPage.kpis[3]:GetText(), "117g 51s", "Stats AH/DE KPI keeps silver so 68g 53s + 117g 51s == 186g 04s")
end)

-- 29. Run-timer row: never truncates time/PB/delta at real WoW glyph widths, zero horizontal jitter, clean 1h+ & pbFlash recovery
test("Run-timer row never truncates digits, never jitters across digit widths and handles 1h+ & pbFlash cleanly", function()
    local env, ns = boot({ locale = "enUS", now = 1700000000 })
    -- Build the timer for the first visit before attaching glyph metrics.
    ns.db.bestRuns = { ["209"] = { key = "209", name = "Zul'Farrak", bestSec = 490, count = 4, totalSec = 2000 } }
    ns.db.run = { key = "209", name = "Zul'Farrak", instanceID = 209, resumedAt = 1700000000 - 251, elapsed = 0, hadActivity = true }
    ns.db.hud.shown = true
    ns.db.hud.mode = "compact"
    ns.db.hud.showRunTimer = true
    ns.HUD.Refresh()

    ns.HUD.SetMode("micro")
    ns.HUD.SetMode("compact")
    local compactBox, microBox
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f.runBlock and f.runTime and f.runZone and f.runPb and f.runDelta then
            compactBox = f
        elseif f.row2 and f.runFs and f.bagIco and f.pipBox then
            microBox = f
        end
    end
    assert(compactBox and microBox, "HUD compactBox and microBox built")

    -- Simulate hinted Inter widths where "04:48" exceeds 38px and "04:11" is narrower.
    local glyphScale = 1.0
    local GLYPH_W = {
        ["0"] = 8.3, ["1"] = 5.1, ["2"] = 7.7, ["3"] = 7.9, ["4"] = 8.4,
        ["5"] = 7.6, ["6"] = 7.9, ["7"] = 7.1, ["8"] = 8.1, ["9"] = 7.9,
        [":"] = 4.2, ["+"] = 8.4, ["-"] = 5.8,
    }
    local function attachRealisticMetrics(fs)
        if not fs then return end
        local function widthOf(self)
            local s = tostring(self._text or "")
            local sum = 0
            for j = 1, #s do
                local ch = s:sub(j, j)
                sum = sum + (GLYPH_W[ch] or 7.2)
            end
            return sum * glyphScale
        end
        fs.GetStringWidth = widthOf
        fs.GetUnboundedStringWidth = widthOf
    end
    for _, fs in ipairs({
        compactBox.runTime, compactBox.runZone, compactBox.runPb, compactBox.runDelta, compactBox.runMeasure,
        microBox.runFs, microBox.bagFs, microBox.runMeasure,
    }) do
        attachRealisticMetrics(fs)
    end
    -- Clear cache so realistic glyph widths are measured fresh
    compactBox._runSlotCache = {}
    microBox._runSlotCache = {}

    -- No record yet. On one line the zone must clear even the widest clock.
    local record = ns.db.bestRuns["209"]
    ns.db.bestRuns["209"] = nil
    ns.db.run.resumedAt = 1700000000 - 288
    ns.HUD.Refresh()
    eq(compactBox.runBlock:GetHeight(), 30)
    local _, _, _, plainX = compactBox.runZone:GetPoint(1)
    assert(plainX >= 6 + math.ceil(compactBox.runTime:GetStringWidth()) + 4)

    -- With a best, zone and trophy share the upper line. The clock and
    -- delta must both clear the pace bar on the lower line.
    local function checkPace()
        local _, _, _, zoneX, zoneY = compactBox.runZone:GetPoint(1)
        local _, _, _, clockX, clockY = compactBox.runTime:GetPoint(1)
        local _, _, _, _, deltaY = compactBox.runDelta:GetPoint(1)
        eq(compactBox.runBlock:GetHeight(), 48)
        eq(zoneX, clockX)
        assert(zoneY - clockY >= 17)
        assert(math.abs(clockY - deltaY) <= 1)
        assert(compactBox._paceX >= math.ceil(compactBox.runTime:GetStringWidth()) + 6)
        local right = 2 + compactBox.runIco:GetWidth() + clockX + compactBox._paceX + compactBox._paceWidth
        assert(right + 6 + math.ceil(compactBox.runDelta:GetStringWidth()) <= 264)
        eq(compactBox.pace.track:GetWidth(), compactBox._paceWidth)
    end
    ns.db.bestRuns["209"] = record
    ns.db.run.resumedAt = 1700000000 - 251
    ns.HUD.Refresh()
    checkPace()
    local paceX = compactBox._paceX

    eq(compactBox.runTime:GetText(), "04:11", "narrow-digit MM:SS rendered")
    eq(compactBox.runTime:GetWidth(), 0, "runTime stays unbounded so WoW never truncates to 04:...")
    eq(compactBox.runTime._wordWrap, false, "runTime disables word wrap")
    assert(compactBox.runPb:GetWidth() == 0 or compactBox.runPb:GetWidth() >= 100, "runPb never has a tight fixed width")
    eq(compactBox.runPb._wordWrap, false, "runPb disables word wrap")
    assert(compactBox.runDelta:GetWidth() == 0 or compactBox.runDelta:GetWidth() >= 100, "runDelta never has a tight fixed width")
    eq(compactBox.runDelta._wordWrap, false, "runDelta disables word wrap")

    local _, zoneRel1, _, zoneX1 = compactBox.runZone:GetPoint(1)
    local zoneW1 = compactBox.runZone:GetWidth()
    local _, _, _, pbX1 = compactBox.runPb:GetPoint(1)
    eq(zoneRel1, compactBox.runIco, "runZone anchors to runIco instead of jittering runTime")

    -- Advance to wide-digit 04:48 (exact screenshot time where 38px used to clip to "04:...")
    ns.db.run.resumedAt = 1700000000 - 288
    ns.HUD.Refresh()
    eq(compactBox.runTime:GetText(), "04:48", "wide-digit MM:SS rendered")
    eq(compactBox.runTime:GetWidth(), 0, "runTime remains unbounded at 04:48")
    local _, _, _, zoneX2 = compactBox.runZone:GetPoint(1)
    local zoneW2 = compactBox.runZone:GetWidth()
    local _, _, _, pbX2 = compactBox.runPb:GetPoint(1)
    eq(zoneX2, zoneX1, "runZone X does not shift between 04:11 and 04:48")
    eq(zoneW2, zoneW1, "runZone width does not shift between 04:11 and 04:48")
    eq(pbX2, pbX1, "runPb X does not shift between -3:59 and -3:22")
    checkPace()
    eq(compactBox._paceX, paceX, "the pace bar stays put across digit widths")
    assert(zoneW2 >= 75, "Zul'Farrak keeps plenty of unclipped room (" .. tostring(zoneW2) .. ")")

    -- Flip delta sign from ahead (-3:22) to behind (+3:22): right side stays completely steady
    ns.db.run.resumedAt = 1700000000 - (490 + 202)
    ns.HUD.Refresh()
    eq(compactBox.runDelta:GetText(), "+3:22", "positive delta formatted")
    local _, _, _, pbX3 = compactBox.runPb:GetPoint(1)
    eq(pbX3, pbX1, "runPb X does not jump across -/+ sign flip")

    -- 1h+ run with 1h+ PB: runTime stays unbounded and runZone never overlaps trophy icon
    ns.db.bestRuns["209"].bestSec = 4090 -- 01:08:10
    ns.db.run.resumedAt = 1700000000 - 3888 -- 01:04:48
    ns.HUD.Refresh()
    eq(compactBox.runTime:GetText(), "01:04:48", "1h+ run time formatted")
    eq(compactBox.runTime:GetWidth(), 0, "1h+ runTime stays unbounded")
    local _, _, _, zoneX1h = compactBox.runZone:GetPoint(1)
    local _, _, _, pbX1h = compactBox.runPb:GetPoint(1)
    checkPace()
    local icoW = compactBox.runIco:GetWidth()
    local pbW = math.ceil(compactBox.runPb:GetStringWidth())
    local trophyLeft = 266 + pbX1h - pbW - 4 - 12
    if compactBox.runZone:IsShown() then
        local zoneRight = 2 + icoW + zoneX1h + compactBox.runZone:GetWidth()
        assert(zoneRight <= trophyLeft - 6,
            ("1h+ runZone never overlaps trophy (zoneRight=%d, trophyLeft=%d)"):format(zoneRight, trophyLeft))
    end

    -- pbFlash ("New best!") sets bounded width, and the next active run cleanly resets runTime back to unbounded (0)
    ns.Tracker.FinishRun(1700000000, true)
    ns.HUD.Refresh()
    eq(compactBox.runTime:GetText(), ns.L.NEW_PB, "pbFlash displays New best!")
    assert(compactBox.runTime:GetWidth() > 0, "pbFlash bounds banner width to tile")
    ns.db.run = { key = "209", name = "Zul'Farrak", instanceID = 209, resumedAt = 1700000000 - 288, elapsed = 0, hadActivity = true }
    ns.HUD.Refresh()
    eq(compactBox.runTime:GetWidth(), 0, "returning to active run after pbFlash resets runTime to unbounded")

    -- Scale change invalidates cached slot widths so wider rendered glyphs are re-measured
    glyphScale = 1.15
    ns.db.hud.scale = 1.15
    ns.HUD.Refresh()
    local _, _, _, zoneXScaled = compactBox.runZone:GetPoint(1)
    eq(zoneXScaled, zoneX2, "the upper line stays aligned with the icon")
    assert(compactBox._paceX > paceX, "scale change invalidates run-slot cache and re-measures wider glyphs")
    checkPace()
    glyphScale = 1.0
    ns.db.hud.scale = 1.0

    -- Micro bar row 2: bag icon stays rock-steady across narrow/wide digits (04:11 vs 04:48)
    ns.db.hud.mode = "micro"
    env.state.bags[0] = { slots = 4, bagType = 0, items = { [1] = { itemID = 1 }, [2] = { itemID = 1 } } }
    env.FireEvent("BAG_UPDATE_DELAYED")
    ns.db.run = { key = "209", name = "Zul'Farrak", instanceID = 209, resumedAt = 1700000000 - 251, elapsed = 0, hadActivity = true }
    ns.HUD.Refresh()
    local _, bagRel1, _, bagX1 = microBox.bagIco:GetPoint(1)
    local microW1 = microBox:GetWidth()
    eq(bagRel1, microBox.runIco, "micro bagIco anchors to runIco instead of jittering runFs")
    assert(microBox.runFs:GetWidth() == 0 or microBox.runFs:GetWidth() >= 100, "micro runFs never has a tight fixed width")

    ns.db.run.resumedAt = 1700000000 - 288
    ns.HUD.Refresh()
    local _, _, _, bagX2 = microBox.bagIco:GetPoint(1)
    local microW2 = microBox:GetWidth()
    eq(bagX2, bagX1, "micro bagIco X does not jitter between 04:11 and 04:48")
    eq(microW2, microW1, "micro bar width does not jitter between 04:11 and 04:48")

    -- Combat lockdown: refreshing both HUD modes during combat never taints or errors
    env.state.combat = true
    ns.HUD.Refresh()
    ns.db.hud.mode = "compact"
    ns.HUD.Refresh()
    env.state.combat = false
end)

test("30. HUD top-anchor migration, drag normalization & steady New-session reset", function()
    local function attachScreenGeometry(env, root)
        local screenW, screenH = 1920, 1080
        env.UIParent._width, env.UIParent._height = screenW, screenH
        env.UIParent._left, env.UIParent._bottom = 0, 0
        env.UIParent._scale = 1
        local function resolveRect()
            local pt, _, relPt, x, y = root:GetPoint(1)
            local s = root:GetScale() or 1
            local w, h = (root:GetWidth() or 0) * s, (root:GetHeight() or 0) * s
            local rx = (relPt:find("LEFT") and 0) or (relPt:find("RIGHT") and screenW) or (screenW * 0.5)
            local ry = (relPt:find("BOTTOM") and 0) or (relPt:find("TOP") and screenH) or (screenH * 0.5)
            local ax, ay = rx + (x or 0) * s, ry + (y or 0) * s
            local left = (pt:find("LEFT") and ax) or (pt:find("RIGHT") and (ax - w)) or (ax - w * 0.5)
            local top = (pt:find("TOP") and ay) or (pt:find("BOTTOM") and (ay + h)) or (ay + h * 0.5)
            return left / s, (left + w) / s, top / s, (top - h) / s
        end
        function root:GetLeft() local l = resolveRect(); return l end
        function root:GetRight() local _, r = resolveRect(); return r end
        function root:GetTop() local _, _, t = resolveRect(); return t end
        function root:GetBottom() local _, _, _, b = resolveRect(); return b end
    end

    -- 1. Fresh install defaults to TOPRIGHT anchor and keeps lootBlock hidden when showLootTicker is false
    local env0, ns0 = boot({ locale = "enUS", now = 1700000000 })
    eq(ns0.db.hud.point, "TOPRIGHT", "default HUD point is TOPRIGHT")
    eq(ns0.db.hud.relPoint, "TOPRIGHT", "default HUD relPoint is TOPRIGHT")
    ns0.db.hud.shown = true
    ns0.db.hud.showLootTicker = false
    ns0.HUD.Refresh()
    local c0
    for i = 1, #env0.state.frames do
        local f = env0.state.frames[i]
        if f.lootBlock and f.lootEmpty and f.newBtn then c0 = f; break end
    end
    assert(c0, "compact HUD found")
    eq(c0.lootBlock:IsShown(), false, "lootBlock stays hidden when showLootTicker is disabled")

    -- 2. Legacy RIGHT anchor at non-1.0 scale migrates pixel-accurately to TOPRIGHT
    local env, ns = boot({
        locale = "enUS",
        now = 1700000000,
        savedDB = {
            schema = 3,
            tourSeen = true,
            hud = {
                shown = true,
                mode = "compact",
                scale = 1.2,
                showLootTicker = true,
                lootLines = 3,
                point = "RIGHT",
                relPoint = "RIGHT",
                x = -36,
                y = 40,
            },
        },
    })
    local root = env.HIVEFarmHUD
    assert(root, "HIVEFarmHUD created")
    attachScreenGeometry(env, root)
    -- Re-seed legacy RIGHT point after geometry helper is attached and trigger migration via Refresh
    ns.db.hud.point, ns.db.hud.relPoint, ns.db.hud.x, ns.db.hud.y = "RIGHT", "RIGHT", -36, 40
    root:ClearAllPoints()
    root:SetPoint("RIGHT", env.UIParent, "RIGHT", -36, 40)
    local expectedRight = root:GetRight() * root:GetScale()
    local expectedTop = root:GetTop() * root:GetScale()
    ns.HUD.Refresh()
    eq(ns.db.hud.point, "TOPRIGHT", "legacy RIGHT anchor migrates to TOPRIGHT")
    eq(ns.db.hud.relPoint, "TOPRIGHT", "legacy RIGHT relPoint migrates to TOPRIGHT")
    assert(math.abs(root:GetRight() * root:GetScale() - expectedRight) <= 1, "right screen edge preserved on migration")
    assert(math.abs(root:GetTop() * root:GetScale() - expectedTop) <= 1, "top screen edge preserved on migration")

    -- 3. Left-side drag ending with WoW CENTER/LEFT anchor normalizes to TOPLEFT without shifting
    root:ClearAllPoints()
    root:SetPoint("LEFT", env.UIParent, "LEFT", 48, 25)
    local leftEdgeBefore = root:GetLeft() * root:GetScale()
    local topEdgeBefore = root:GetTop() * root:GetScale()
    root._scripts.OnDragStop(root)
    eq(ns.db.hud.point, "TOPLEFT", "left-side drag normalizes to TOPLEFT")
    eq(ns.db.hud.relPoint, "TOPLEFT", "left-side drag relPoint normalizes to TOPLEFT")
    assert(math.abs(root:GetLeft() * root:GetScale() - leftEdgeBefore) <= 1, "left edge preserved after drag")
    assert(math.abs(root:GetTop() * root:GetScale() - topEdgeBefore) <= 1, "top edge preserved after drag")

    -- Move back to right half via child stopRootDrag path
    local compactBox
    for i = 1, #env.state.frames do
        local f = env.state.frames[i]
        if f.lootBlock and f.lootEmpty and f.newBtn then compactBox = f; break end
    end
    assert(compactBox, "compactBox found")
    root:ClearAllPoints()
    root:SetPoint("RIGHT", env.UIParent, "RIGHT", -40, 30)
    compactBox.gphBlock._scripts.OnDragStop(compactBox.gphBlock)
    eq(ns.db.hud.point, "TOPRIGHT", "child stopRootDrag normalizes right-side drop to TOPRIGHT")

    -- 4. Ready state hides empty loot block & New; running with 0 drops shows compact loot block; steady width across drops
    ns.db.hud.scale = 1.0
    ns.HUD.Refresh()
    local baseW, readyH = root:GetWidth(), root:GetHeight()
    local baseTop = root:GetTop()
    eq(compactBox.lootBlock:IsShown(), false, "lootBlock hidden in Ready state before starting")
    eq(compactBox.newBtn:IsShown(), false, "New button hidden in Ready state")
    eq(compactBox.lootFoot, nil, "no More toggle before the first drops")

    ns.Tracker.StartSession()
    ns.HUD.Refresh()
    local emptyH = root:GetHeight()
    assert(emptyH > readyH, "running with 0 drops shows compact loot placeholder")
    eq(compactBox.lootBlock:IsShown(), true, "lootBlock visible once session starts even at 0 drops")
    eq(compactBox.lootEmpty:IsShown(), true, "empty drop list displays calm placeholder")
    local baseH
    for k = 1, 5 do
        local iid = 9100 + k
        env.state.items[iid] = {
            id = iid,
            name = "Test Shard #" .. k,
            link = ("|cff0070dd|Hitem:%d::::::::60:::::::|h[Test Shard #%d]|h|r"):format(iid, k),
            quality = 3,
            icon = 132886,
            sellPrice = 5000 * k,
            bindType = 0,
            classID = 7,
        }
        env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. env.state.items[iid].link .. ".")
        ns.HUD.Refresh()
        if k == 1 then
            baseH = root:GetHeight()
            assert(baseH > emptyH, "first drop expands from compact 1-row empty loot height to 3 rows")
        end
        eq(root:GetWidth(), baseW, "HUD width unchanged at " .. k .. " drops")
        eq(root:GetHeight(), baseH, "HUD height unchanged at " .. k .. " drops")
        eq(root:GetTop(), baseTop, "HUD top edge unchanged at " .. k .. " drops")
    end
    eq(compactBox.lootEmpty:IsShown(), false, "empty placeholder hides once drops arrive")
    eq(compactBox.lootFoot:IsShown(), true, "More toggle shows inline when drops exceed 3")

    -- Click New (1st click -> Sure?) and Sure? (2nd click -> cleared) while hovering New button
    compactBox.newBtn._scripts.OnEnter(compactBox.newBtn)
    compactBox.newBtn:Click("LeftButton")
    eq(root:GetHeight(), baseH, "HUD height unchanged on 1st New click (Sure?)")
    eq(root:GetTop(), baseTop, "HUD top edge unchanged on 1st New click (Sure?)")
    local confirmTip = table.concat(env.GameTooltip.lines, "\n")
    assert(confirmTip:find(ns.L.TIP_NEW_CONFIRM, 1, true) ~= nil, "New tooltip updates to confirm text on 1st click")

    compactBox.newBtn:Click("LeftButton")
    eq(root:GetWidth(), baseW, "HUD width identical after Sure? reset")
    eq(root:GetHeight(), readyH, "HUD returns to clean Ready height after Sure? reset")
    eq(root:GetTop(), baseTop, "HUD top edge identical after Sure? reset (no vertical shift)")
    eq(compactBox.lootBlock:IsShown(), false, "lootBlock hides again in Ready state after New reset")
    eq(compactBox.lootFoot:IsShown(), false, "More toggle hides after New reset")
    local clearedTip = table.concat(env.GameTooltip.lines, "\n")
    assert(clearedTip:find(ns.L.TIP_NEW_SESSION, 1, true) ~= nil, "New tooltip refreshes immediately after 2nd click")
    local chatCountAfterReset = #env.state.chat
    compactBox.newBtn:Click("LeftButton")
    eq(#env.state.chat, chatCountAfterReset, "clicking soft-disabled New button is a quiet no-op")

    -- 5. Expanding via More grows downward only (top edge stays fixed), and New collapses cleanly without moving top
    ns.Tracker.StartSession()
    for k = 1, 5 do
        local iid = 9100 + k
        env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. env.state.items[iid].link .. ".")
    end
    ns.HUD.Refresh()
    compactBox.lootExpandBtn._scripts.OnClick(compactBox.lootExpandBtn)
    assert(root:GetHeight() > baseH, "More expands HUD downward")
    eq(root:GetTop(), baseTop, "expanding More keeps HUD top edge rock-steady")
    compactBox.newBtn:Click("LeftButton")
    compactBox.newBtn:Click("LeftButton")
    eq(root:GetHeight(), readyH, "New reset from expanded list returns cleanly to Ready height")
    eq(root:GetTop(), baseTop, "New reset from expanded list keeps HUD top edge rock-steady")

    -- 6. Frameless + Combat lockdown safety
    ns.db.hud.frameless = true
    ns.HUD.Refresh()
    eq(compactBox.lootBlock:IsShown(), false, "frameless empty drop list stays hidden")
    env.state.combat = true
    ns.HUD.Refresh()
    env.state.combat = false
end)

test("31. Shared profit margin (saved 10% + menu), [x] skip icon button & combat-lockdown safety", function()
    -- 1. Default margin & DB sanitization (preserves 0, clamps out-of-range)
    local _, ns0 = boot({ locale = "deDE", now = 1700000000, savedDB = { schema = 3, tourSeen = true, prices = { deMinMarginPct = 0 } } })
    eq(ns0.db.prices.deMinMarginPct, 0, "saved 0% margin is preserved")
    eq(ns0.Prices.GetMinProfitPct(), 0, "getter returns 0% when set to 0")

    local _, nsC = boot({ locale = "deDE", now = 1700000000, savedDB = { schema = 3, tourSeen = true, prices = { deMinMarginPct = 250 } } })
    eq(nsC.db.prices.deMinMarginPct, 100, "oversized margin clamps to 100")

    -- 2. Existing enchanters retain their original selection.
    local env, ns = boot({ locale = "deDE", now = 1700000000, enchanter = true,
        savedDB = { schema = 3, prices = { deMinMarginPct = 10 } } })
    eq(ns.Prices.GetMinProfitPct(), 10, "saved 10% applies to both comparisons")
    ns.db.prices.deductAHCut = false
    ns.db.hud.shown = true

    -- Exact boundary checks on Prices.MeetsMinProfit
    eq(ns.Prices.MeetsMinProfit(10025, 10000), false, "+25c (+0.25%) rejected at 10% margin")
    eq(ns.Prices.MeetsMinProfit(10999, 10000), false, "+9.99% rejected at 10% margin")
    eq(ns.Prices.MeetsMinProfit(11000, 10000), true, "exact +10.00% accepted at 10% margin")
    eq(ns.Prices.MeetsMinProfit(500, 0), true, "0c vendor item with positive DE value accepted")
    eq(ns.Prices.MeetsMinProfit(10000, 10000), false, "zero gain always rejected")

    local tinyBoP = "|cff1eff00|Hitem:51001::::::::60:::::::|h[Winzgewinn-Gürtel]|h|r"      -- 1g vendor, 1g 25c DE (+0.25%)
    local borderBoP = "|cff1eff00|Hitem:51002::::::::60:::::::|h[Zehnprozent-Armschienen]|h|r" -- 1g vendor, 1g 10s DE (+10%)
    local bigBlue = "|cff0070dd|Hitem:51003::::::::60:::::::|h[Splitterklinge]|h|r"           -- 1g vendor, 2g 50s DE (+150%)
    local ahBoE = "|cff1eff00|Hitem:51004::::::::60:::::::|h[Auktions-Stiefel]|h|r"           -- 1g vendor, 2g AH, 2g 15s DE (+7.5% vs AH)
    local clam = "|cffffffff|Hitem:51005::::::::60:::::::|h[Kleine Muschel]|h|r"
    local slowBoE = "|cff1eff00|Hitem:51006::::::::60:::::::|h[Ladenhüter-Gürtel]|h|r"       -- 1g vendor, fresh slow TSM (saleRate 0.01), 1g 5s DE (+5%)
    local staleBoE = "|cff1eff00|Hitem:51007::::::::60:::::::|h[Veraltete Stiefel]|h|r"      -- 1g vendor, stale 4d AH, 1g 5s DE (+5%)

    env.state.items[51001] = { id = 51001, name = "Winzgewinn-Gürtel", link = tinyBoP, quality = 2, icon = 132501, sellPrice = 10000, bindType = 1, classID = 4 }
    env.state.items[51002] = { id = 51002, name = "Zehnprozent-Armschienen", link = borderBoP, quality = 2, icon = 132606, sellPrice = 10000, bindType = 1, classID = 4 }
    env.state.items[51003] = { id = 51003, name = "Splitterklinge", link = bigBlue, quality = 3, icon = 135324, sellPrice = 10000, bindType = 1, classID = 2 }
    env.state.items[51004] = { id = 51004, name = "Auktions-Stiefel", link = ahBoE, quality = 2, icon = 132541, sellPrice = 10000, bindType = 2, classID = 4 }
    env.state.items[51005] = { id = 51005, name = "Kleine Muschel", link = clam, quality = 1, icon = 134432, sellPrice = 100, bindType = 0, classID = 15 }
    env.state.items[51006] = { id = 51006, name = "Ladenhüter-Gürtel", link = slowBoE, quality = 2, icon = 132502, sellPrice = 10000, bindType = 2, classID = 4 }
    env.state.items[51007] = { id = 51007, name = "Veraltete Stiefel", link = staleBoE, quality = 2, icon = 132542, sellPrice = 10000, bindType = 2, classID = 4 }

    env.TSM_API = {
        ToItemString = function(l)
            local id = tostring(l):match("item:(%d+)")
            return id and ("i:" .. id) or nil
        end,
        IsCustomPriceValid = function() return true end,
        GetCustomPriceValue = function(src, itemStr)
            if itemStr == "i:51006" then
                if src == "DBRegionSaleRate" then return 1 end -- 0.01 < 0.03 -> slow BoE
                if src == "Destroy" then return nil end        -- DE value comes from Auctionator mock below
                return 80000
            end
            return nil
        end,
    }
    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, l)
                    if l == ahBoE then return 20000 end    -- 2g AH
                    if l == staleBoE then return 90000 end -- 9g stale AH
                    return nil
                end,
                GetAuctionAgeByItemLink = function(_, l)
                    if l == staleBoE then return 4 end -- stale (>= 2d)
                    return 0
                end,
                GetDisenchantPriceByItemLink = function(_, l)
                    if l == tinyBoP then return 10025 end   -- +25c (+0.25%)
                    if l == borderBoP then return 11000 end -- +10s (+10%)
                    if l == bigBlue then return 25000 end   -- +1g 50s (+150%)
                    if l == ahBoE then return 21500 end     -- +15s over 2g AH (+7.5%)
                    if l == slowBoE then return 10500 end   -- +5s over 1g vendor (+5%)
                    if l == staleBoE then return 10500 end  -- +5s over 1g vendor (+5%)
                    return nil
                end,
            },
        },
    }

    env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    ns.Tracker.StartSession()
    env.state.bags[0].items = {
        [1] = { itemID = 51001, stackCount = 1, hyperlink = tinyBoP, isBound = true },
        [2] = { itemID = 51002, stackCount = 1, hyperlink = borderBoP, isBound = true },
        [3] = { itemID = 51003, stackCount = 1, hyperlink = bigBlue, isBound = true },
        [4] = { itemID = 51004, stackCount = 1, hyperlink = ahBoE, isBound = false },
        [5] = { itemID = 51005, stackCount = 1, hyperlink = clam, hasLoot = true },
        [6] = { itemID = 51006, stackCount = 1, hyperlink = slowBoE, isBound = false },
        [7] = { itemID = 51007, stackCount = 1, hyperlink = staleBoE, isBound = false },
    }
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tinyBoP .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. borderBoP .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. bigBlue .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. ahBoE .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. clam .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. slowBoE .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. staleBoE .. ".")
    env.FireEvent("BAG_UPDATE_DELAYED")
    ns.HUD.Refresh()

    -- Prices.Evaluate may use VND for a slow market even when a sale would lose gold.
    local vTiny, sTiny = ns.Prices.Evaluate(tinyBoP, 51001)
    eq(sTiny, "VND", "BoP with +25c DE gain falls back to vendor price at 10% margin")
    eq(vTiny, 10000, "BoP with +25c DE gain uses vendor price")
    local vSlow, sSlow, _, staleSlow = ns.Prices.Evaluate(slowBoE, 51006)
    eq(sSlow, "VND", "fresh slow BoE with +5% DE gain falls back to vendor at 10% margin")
    eq(vSlow, 10000, "fresh slow BoE uses vendor price")
    eq(staleSlow, false, "fresh slow BoE is not stale")
    local vStale, sStale, _, staleFlag = ns.Prices.Evaluate(staleBoE, 51007)
    eq(sStale, "VND", "stale-AH green BoE with +5% DE gain values at vendor")
    eq(vStale, 10000, "stale-AH green BoE uses vendor price")
    eq(staleFlag, true, "stale-AH green BoE keeps stale flag so merchant auto-sell never sells potentially valuable BoE")
    local vBorder, sBorder = ns.Prices.Evaluate(borderBoP, 51002)
    eq(sBorder, "ATR-DE", "BoP with exact +10% DE gain uses DE price")
    eq(vBorder, 11000, "BoP with exact +10% DE gain gets DE value")

    -- Only the low-margin bound piece belongs at the merchant.
    local mCands = ns.BagActions.ScanMerchant()
    eq(#mCands, 1, "only the below-margin tinyBoP is queued for merchant sell")
    local mIds = {}
    for i = 1, #mCands do mIds[mCands[i].id] = true end
    eq(mIds[51001], true, "tinyBoP is cleanly sellable at merchant")
    eq(mIds[51006], nil, "slow sales do not cancel the higher auction price")
    eq(mIds[51007], nil, "stale-AH green BoE stays intentionally protected from merchant auto-sell")

    -- DE queue has ONLY bigBlue (+150%) and borderBoP (+10%); tinyBoP, ahBoE, slowBoE & staleBoE excluded
    local deQ = ns.Disenchant.GetQueue()
    eq(#deQ, 2, "DE queue excludes below-margin items at 10% margin")
    eq(deQ[1].id, 51003, "highest DE gain (bigBlue) is first in queue")
    eq(deQ[1].gainPct, 150, "candidate stores rounded gainPct")
    eq(deQ[2].id, 51002, "exact 10% candidate (borderBoP) is second in queue")

    -- 3. Prices tab menu control changes margin live.
    ns.Window.Show("prices")
    local pricesPage
    for i = 1, #env.state.frames do
        local fr = env.state.frames[i]
        if fr.profitSeg and fr.tBoP then pricesPage = fr; break end
    end
    assert(pricesPage, "Prices tab profitSeg control built")
    eq(#pricesPage.profitSeg.buttons, 3, "profitSeg exposes 3 preset steps (0/5/20%)")

    -- The slow item is more valuable intact even at 0%.
    pricesPage.profitSeg.buttons[1]:Click("LeftButton")
    eq(ns.db.prices.deMinMarginPct, 0, "clicking 0% updates deMinMarginPct live")
    eq(#ns.Disenchant.GetQueue(), 4, "at 0% stale and more valuable items remain protected")
    eq(#ns.BagActions.ScanMerchant(), 0, "at 0% margin below-margin items become DE and leave merchant sell")

    -- Click 20% -> only bigBlue (+150%) remains
    pricesPage.profitSeg.buttons[3]:Click("LeftButton")
    eq(ns.db.prices.deMinMarginPct, 20, "clicking 20% updates deMinMarginPct live")
    eq(#ns.Disenchant.GetQueue(), 1, "at 20% margin only bigBlue (+150%) remains")

    -- Restore 10% directly in DB -> saved custom/legacy values stay respected and visible
    ns.db.prices.deMinMarginPct = 10
    ns.Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    eq(ns.Prices.GetMinProfitPct(), 10, "saved 10% margin stays respected")
    eq(#ns.Disenchant.GetQueue(), 2, "2 items back in DE queue at 10%")
    assert(pricesPage.profitLbl:GetText():find("10%%", 1), "non-preset saved margin stays visible on caption")

    -- 4. Crisp [x] skip icon button on HUD (Compact, Micro, Frameless) and Session Window
    local hudDe = env.HIVEFarmHUDDisenchantBtn
    assert(hudDe and hudDe.skipBtn and hudDe.skipSep, "HUD DE overlay has skipBtn and skipSep")
    eq(hudDe:IsShown(), true, "HUD DE button visible")
    eq(hudDe.skipBtn:IsShown(), true, "HUD DE [x] skip button visible")
    eq(hudDe.skipSep:IsShown(), true, "HUD DE separator visible in framed mode")
    eq(hudDe.skipBtn.ico._farmGlyph, "chevron-right", "skip button uses crisp vector chevron-right icon")
    assert(hudDe.skipBtn:GetFrameLevel() > hudDe:GetFrameLevel(), "skipBtn sits above secure DE button")

    -- Frameless hides separator but keeps [x] icon button clickable
    ns.db.hud.frameless = true
    ns.HUD.Refresh()
    eq(hudDe.skipSep:IsShown(), false, "frameless mode hides skip separator")
    eq(hudDe.skipBtn:IsShown(), true, "frameless mode keeps [x] skip button visible")
    ns.db.hud.frameless = false
    ns.HUD.Refresh()

    -- Session window DE button also gets [x] skip control
    ns.Window.Show("session")
    local winDe = env.HIVEFarmWinDisenchantBtn
    assert(winDe and winDe.skipBtn, "Window DE overlay has skipBtn")
    eq(winDe:IsShown(), true, "Window DE button shown")
    eq(winDe.skipBtn:IsShown(), true, "Window DE [x] skip button shown")

    -- Hover tooltip on [x] shows current item name, click skips it, keeps skipped BoP safe from auto-sell & updates tooltip
    hudDe.skipBtn._scripts.OnEnter(hudDe.skipBtn)
    local tip1 = table.concat(env.GameTooltip.lines, "\n")
    assert(tip1:find("Splitterklinge", 1, true) ~= nil, "skip tooltip names current top DE item")
    hudDe.skipBtn:Click("LeftButton")
    eq(#ns.Disenchant.GetQueue(), 1, "clicking [x] removes top item from DE queue")
    eq(ns.Disenchant.GetQueue()[1].id, 51002, "next DE item (borderBoP) advances to top")
    local tip2 = table.concat(env.GameTooltip.lines, "\n")
    assert(tip2:find("Zehnprozent-Armschienen", 1, true) ~= nil, "skip tooltip updates immediately to next DE item")
    local mAfterSkip = ns.BagActions.ScanMerchant()
    local skippedSold = false
    for i = 1, #mAfterSkip do if mAfterSkip[i].id == 51003 then skippedSold = true end end
    eq(skippedSold, false, "skipped BoP item stays safely protected from merchant auto-sell")

    -- Combat lockdown: clicking [x] or refreshing in combat never triggers ADDON_ACTION_BLOCKED (even with protected-ancestor guard)
    env.state.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    hudDe.skipBtn:Click("LeftButton")
    eq(#ns.Disenchant.GetQueue(), 1, "skip click is ignored during combat lockdown")
    ns.HUD.Refresh()
    ns.Window.Refresh()
    env.state.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    eq(hudDe:IsShown(), true, "HUD DE button restored after combat")

    -- Right-click on Window [x] also dismisses final DE item -> HUD smoothly falls through to Open Container (no [x] on Open)
    winDe.skipBtn:Click("RightButton")
    eq(#ns.Disenchant.GetQueue(), 0, "Right-clicking Window [x] dismisses final DE item from queue")
    eq(winDe:IsShown(), false, "Window DE button hides when queue is empty")
    eq(ns.BagActions.GetHudAction().kind, "open", "HUD falls through to Open Container after dismissing all DE items")
    eq(hudDe:IsShown(), true, "HUD secure button stays active for Open Container")
    eq(hudDe.skipBtn:IsShown(), false, "Open Container hides DE [x] skip button")
    eq(hudDe.skipSep:IsShown(), false, "Open Container hides DE skip separator")
end)

-- ---------------------------------------------------------------------------
-- 32. Skip [x] hover persistence across 1s HUD ticks, crisp sizing & zero churn
-- ---------------------------------------------------------------------------
test("32. Skip [x] keeps hover across 1s ticks, uses crisp >=12px icon and avoids geometry churn", function()
    local env, ns = boot({ locale = "enUS", now = 1700000000, enchanter = true })
    ns.db.hud.shown = true

    local g1 = "|cff0070dd|Hitem:52001::::::::60:::::::|h[Gahz'rilla Scale Armor]|h|r"
    local g2 = "|cff1eff00|Hitem:52002::::::::60:::::::|h[Sandfury Bracers]|h|r"
    env.state.items[52001] = { id = 52001, name = "Gahz'rilla Scale Armor", link = g1, quality = 3, sellPrice = 14000, icon = 132624, classID = 4, bindType = 1 }
    env.state.items[52002] = { id = 52002, name = "Sandfury Bracers", link = g2, quality = 2, sellPrice = 5000, icon = 132606, classID = 4, bindType = 1 }
    env.Auctionator = {
        API = {
            v1 = {
                GetDisenchantPriceByItemLink = function(_, l)
                    if l == g1 then return 17100 end -- +31s (+22%)
                    if l == g2 then return 9000 end  -- +40s (+80%)
                    return nil
                end,
            },
        },
    }

    env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
    ns.Tracker.StartSession()
    env.state.bags[0].items = {
        [1] = { itemID = 52001, hyperlink = g1, stackCount = 1, isBound = true },
        [2] = { itemID = 52002, hyperlink = g2, stackCount = 1, isBound = true },
    }
    env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. g1 .. ".")
    env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. g2 .. ".")
    env.FireEvent("BAG_UPDATE_DELAYED")
    ns.HUD.Refresh()

    local hudDe = env.HIVEFarmHUDDisenchantBtn
    assert(hudDe and hudDe.skipBtn and hudDe.skipBtn.border, "HUD DE overlay has bordered skipBtn")
    eq(hudDe.skipBtn:GetWidth(), 28, "Compact HUD skipBtn uses generous 28px width")
    eq(hudDe.skipBtn:GetHeight(), 26, "Compact HUD skipBtn fills full 26px row height")
    assert(math.abs(hudDe.skipBtn.ico:GetWidth() - 14) < 0.5, "Compact HUD skipBtn icon is crisp 14px")
    local pt, _, relPt, ox, oy = hudDe.skipBtn:GetPoint(1)
    eq(pt, "RIGHT", "skipBtn anchored RIGHT")
    eq(relPt, "RIGHT", "skipBtn anchored to parent RIGHT")
    eq(ox, 0, "skipBtn flush right with zero 1px dead edge")
    eq(oy, 0, "skipBtn vertically centered")

    -- Hover skipBtn (in WoW, parent btn:IsMouseOver() is ALSO true while cursor is on child skipBtn)
    hudDe._mouseOver = true
    hudDe.skipBtn._mouseOver = true
    hudDe.skipBtn._scripts.OnEnter(hudDe.skipBtn)
    assert(hudDe.skipBtn.bg._color[4] > 0.3, "skipBtn shows crimson fill on hover")
    assert(hudDe.skipBtn.border.top._color[4] > 0.6, "skipBtn shows emberRim border on hover")
    eq(hudDe.skipBtn.ico._vertexColor[1], 1, "skipBtn icon lifts to crisp white on hover")
    eq(hudDe.skipSep:GetAlpha(), 0, "skipSep fades out while skipBtn border is active")

    -- Count ClearAllPoints calls on btn/skipBtn during repeated 1s HUD ticks (must stay zero)
    local btnClears, skipClears = 0, 0
    local origBtnClear = hudDe.ClearAllPoints
    local origSkipClear = hudDe.skipBtn.ClearAllPoints
    hudDe.ClearAllPoints = function(self) btnClears = btnClears + 1; return origBtnClear(self) end
    hudDe.skipBtn.ClearAllPoints = function(self) skipClears = skipClears + 1; return origSkipClear(self) end

    -- Simulate 3 consecutive 1-second ticker refreshes while hovering [x]
    for _ = 1, 3 do
        ns.HUD.Refresh()
    end
    eq(btnClears, 0, "steady 1s HUD ticks do not churn ClearAllPoints on DE overlay")
    eq(skipClears, 0, "steady 1s HUD ticks do not churn ClearAllPoints on skipBtn")
    assert(hudDe.skipBtn.bg._color[4] > 0.3, "skipBtn hover fill survives 1s HUD ticks")
    assert(hudDe.skipBtn.border.top._color[4] > 0.6, "skipBtn hover border survives 1s HUD ticks")
    eq(hudDe.skipBtn.ico._vertexColor[1], 1, "skipBtn white hover icon survives 1s HUD ticks")
    eq(hudDe.border.top._color[1], ns.UI.COLOR.edge[1], "parent DE button stays unhovered while child skipBtn is hovered")

    -- Click [x] to skip top item (Sandfury Bracers, +40s) while mouse stays on [x] -> hover persists on item 2
    hudDe.skipBtn:Click("LeftButton")
    eq(#ns.Disenchant.GetQueue(), 1, "skipping top item leaves second item")
    eq(ns.Disenchant.GetQueue()[1].id, 52001, "Gahz'rilla Scale Armor advances to top")
    assert(hudDe.skipBtn.bg._color[4] > 0.3, "skipBtn hover stays active across multi-skip")
    assert(hudDe.skipBtn.border.top._color[4] > 0.6, "skipBtn hover border stays active across multi-skip")

    -- Move cursor from [x] onto main Disenchant button -> main hover lights up & survives 1s ticks
    hudDe.skipBtn._mouseOver = false
    hudDe.skipBtn._scripts.OnLeave(hudDe.skipBtn)
    eq(hudDe.skipBtn.bg._color[4], 0, "skipBtn hover clears on OnLeave")
    eq(hudDe.skipBtn.border.top._color[4], 0, "skipBtn border clears on OnLeave")
    eq(hudDe.skipSep:GetAlpha(), 1, "skipSep reappears on OnLeave")

    -- Occluded HUD check: if another DIALOG frame covers HUD (so _mouseOver=true geometrically, _hovered=false),
    -- 1s HUD ticks must NOT falsely light up the hidden skipBtn or btn
    hudDe.skipBtn._mouseOver = true
    hudDe._mouseOver = true
    ns.HUD.Refresh()
    eq(hudDe.skipBtn.bg._color[4], 0, "occluded skipBtn (_hovered=false) does not falsely light up on 1s tick")
    eq(hudDe.border.top._color[1], ns.UI.COLOR.edge[1], "occluded DE button (_hovered=false) does not falsely light up on 1s tick")
    hudDe.skipBtn._mouseOver = false

    hudDe._scripts.OnEnter(hudDe)
    assert(hudDe.border.top._color[4] > 0.5, "main DE button lights up on OnEnter")
    ns.HUD.Refresh()
    assert(hudDe.border.top._color[4] > 0.5, "main DE button hover survives 1s HUD tick")

    -- Frameless mode hover on [x] uses lifted 0.62 ember fill, 0.85 border, keeps skipSep hidden and resets cleanly
    hudDe._mouseOver = false
    hudDe._scripts.OnLeave(hudDe)
    ns.db.hud.frameless = true
    ns.HUD.Refresh()
    eq(hudDe.skipSep:IsShown(), false, "frameless keeps skipSep hidden at rest")
    eq(hudDe.skipBtn.bg._color[4], 0, "frameless skipBtn bg transparent at rest")
    hudDe._mouseOver = true
    hudDe.skipBtn._mouseOver = true
    hudDe.skipBtn._scripts.OnEnter(hudDe.skipBtn)
    eq(hudDe.skipBtn.bg._color[4], 0.72, "frameless skipBtn hover uses calm 0.72 stone fill")
    eq(hudDe.skipBtn.border.top._color[4], 0.85, "frameless skipBtn hover uses 0.85 border")
    ns.HUD.Refresh()
    eq(hudDe.skipBtn.bg._color[4], 0.72, "frameless skipBtn hover survives 1s HUD tick")
    hudDe.skipBtn._mouseOver = false
    hudDe.skipBtn._scripts.OnLeave(hudDe.skipBtn)
    eq(hudDe.skipBtn.bg._color[4], 0, "frameless skipBtn clears hover on OnLeave")
    ns.db.hud.frameless = false
    ns.HUD.Refresh()

    -- Micro mode (24px row) & Session Window (22px row) use >=12px icons and full row height
    hudDe._mouseOver = false
    hudDe._scripts.OnLeave(hudDe)
    ns.HUD.SetMode("micro")
    eq(hudDe.skipBtn:GetWidth(), 24, "Micro HUD skipBtn uses 24px width")
    eq(hudDe.skipBtn:GetHeight(), 24, "Micro HUD skipBtn fills full 24px row height")
    assert(math.abs(hudDe.skipBtn.ico:GetWidth() - 14) < 0.5, "Micro HUD skipBtn icon has an even size around its center")
    ns.HUD.SetMode("compact")

    ns.Window.Show("session")
    local winDe = env.HIVEFarmWinDisenchantBtn
    eq(winDe.skipBtn:GetWidth(), 28, "Window DE skipBtn uses 28px width")
    eq(winDe.skipBtn:GetHeight(), 26, "Window DE skipBtn fills full 26px button height")
    assert(math.abs(winDe.skipBtn.ico:GetWidth() - 14) < 0.5, "Window DE skipBtn icon is crisp 14px")

    -- Combat OnHide on hovered skipBtn / btn resets visuals cleanly without ADDON_ACTION_BLOCKED
    hudDe._mouseOver = true
    hudDe.skipBtn._mouseOver = true
    hudDe.skipBtn._scripts.OnEnter(hudDe.skipBtn)
    env.state.combat = true
    hudDe._scripts.OnHide(hudDe)
    hudDe.skipBtn._scripts.OnHide(hudDe.skipBtn)
    eq(hudDe.skipBtn.bg._color[4], 0, "combat OnHide cleanly clears skipBtn hover visuals")
    eq(env.GameTooltip:IsOwned(hudDe.skipBtn), false, "combat OnHide hides stale skip tooltip")
    env.state.combat = false

    -- Clicking [x] skips btn._targetKey specifically
    local armedKey = ns.Disenchant.GetQueue()[1].key
    eq(hudDe._targetKey, armedKey, "DE button tracks exact armed _targetKey")
    hudDe.skipBtn:Click("LeftButton")
    eq(#ns.Disenchant.GetQueue(), 0, "skip click removes armed _targetKey item")
end)

-- 33. Unreset instance visibility after >60m/no-loot exits, delayed portal reconciliation, fast-loot activity & Drop Toast layout
test("Unreset instance keeps Reset visible after >60m exit, portal drift reconciles, fast-loot counts, Drop Toast centered", function()
    local env, ns = boot({ now = 1700000000, locale = "enUS" })
    ns.HUD.SetShown(true)
    ns.db.hud.lockoutDisplay = "auto"
    ns.db.hud.showResetBtn = true
    ns.HUD.Refresh()

    ns.HUD.SetMode("micro")
    ns.HUD.SetMode("compact")
    local cBox, mBox
    for i = 1, #env.state.frames do
        local fr = env.state.frames[i]
        if fr.lockBlock and fr.lootRows then cBox = fr end
        if fr.pipBox and fr.resetBtn and fr.row2 then mBox = fr end
    end
    assert(cBox and mBox, "compact & micro HUD boxes located")
    eq(cBox.lockBlock:IsShown(), false, "lockBlock hidden initially in open world with 0 lockouts")
    eq(cBox.resetBtn, nil, "Reset is built on the first visit")

    -- Scenario A: a long visit stays counted until one hour after the exit.
    ns.Tracker.StartSession()
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 209
    env.state.instanceName = "Zul'Farrak"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.FireEvent("LOOT_READY") -- fast-loot addons may fire LOOT_READY without LOOT_OPENED
    eq(select(2, ns.Lockouts.GetSlots()), 1, "LOOT_READY inside instance records lockout slot 1")
    eq(cBox.lockBlock:IsShown(), true, "lockBlock shown inside Zul'Farrak")
    eq(cBox.resetBtn._disabled, true, "Reset button disabled while inside instance")

    -- 68 minutes pass while still inside Zul'Farrak.
    env.state.now = env.state.now + 4127
    ns.Lockouts.Prune()
    eq(select(2, ns.Lockouts.GetSlots()), 1, "the current visit cannot expire under the player")
    ns.HUD.Refresh()
    eq(cBox.lockBlock:IsShown(), true, "lockBlock stays shown while still inside")

    -- Leaving the instance starts the full local window and enables Reset.
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.state.zoneName = "Tanaris"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    eq(ns.Lockouts.HasUnresetInstance(), true, "HasUnresetInstance is true immediately after stepping out")
    eq(cBox.lockBlock:IsShown(), true, "Compact HUD keeps lockBlock visible outside unreset dungeon")
    eq(select(4, ns.Lockouts.GetSlots()), 3600)
    eq(cBox.resetBtn:IsShown(), true, "Compact HUD Reset button visible outside unreset dungeon")
    eq(cBox.resetBtn._disabled, false, "Compact HUD Reset button enabled outside unreset dungeon")
    eq(ns.Lockouts.CanReset(false), true, "CanReset returns true outside")

    -- Micro Bar also keeps row2 + enabled Reset button visible
    ns.HUD.SetMode("micro")
    eq(mBox.row2:IsShown(), true, "Micro Bar row2 stays visible outside unreset dungeon")
    eq(mBox.resetBtn:IsShown(), true, "Micro Bar Reset button visible outside unreset dungeon")
    eq(mBox.resetBtn._disabled, false, "Micro Bar Reset button enabled outside unreset dungeon")
    ns.HUD.SetMode("compact")

    -- Reset invalidates the copy but never its visit.
    cBox.resetBtn:Click("LeftButton")
    eq(env.state.resetCalls, 1, "ResetInstances called on click")
    env.FireEvent("CHAT_MSG_SYSTEM", env.INSTANCE_RESET_SUCCESS:format("Zul'Farrak"))
    eq(ns.Lockouts.HasUnresetInstance(), false, "HasUnresetInstance clears after INSTANCE_RESET_SUCCESS")
    eq(cBox.lockBlock:IsShown(), true)
    env.state.now = env.state.now + 3600
    ns.HUD.Refresh()
    eq(cBox.lockBlock:IsShown(), false, "lockBlock collapses after the hour measured from exit")

    -- Scenario B: Delayed portal flip (PLAYER_ENTERING_WORLD fires while IsInInstance() is still true, then flips)
    env.state.now = env.state.now + 30
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 349
    env.state.instanceName = "Maraudon"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    -- No combat/loot inside (stealth/herb/check run) -> lockCount stays 0
    eq(select(2, ns.Lockouts.GetSlots()), 1, "visiting without loot still counts as a new entry")
    -- Portal transition: PLAYER_ENTERING_WORLD fires BEFORE IsInInstance() flips to false (no ZONE_CHANGED_NEW_AREA)
    env.state.now = env.state.now + 120
    local timersBefore = #env.state.timers
    env.FireEvent("PLAYER_ENTERING_WORLD")
    assert(#env.state.timers > timersBefore, "post-portal 1s reconcile timer scheduled")
    eq(ns.Lockouts.GetCurrentInstance() ~= nil, true, "still tracked inside before flip settles")
    -- 1s later IsInInstance() has flipped to false -> follow-up reconcile timer detects exit cleanly!
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.state.zoneName = "Desolace"
    env.state.now = env.state.now + 1
    env.state.timers[#env.state.timers].cb()
    eq(ns.Lockouts.GetCurrentInstance(), nil, "1s reconcile detects delayed exit from Maraudon")
    eq(ns.Lockouts.HasUnresetInstance(), true, "no-loot exit still marks Maraudon as unreset")
    eq(cBox.lockBlock:IsShown(), true, "Compact HUD shows Reset for unreset no-loot run after delayed flip")
    eq(cBox.resetBtn._disabled, false, "Reset button enabled after delayed flip")

    -- After 60 min without resetting, HasUnresetInstance expires cleanly so world HUD stays uncluttered
    env.state.now = env.state.now + 3601
    eq(ns.Lockouts.HasUnresetInstance(), false, "unreset instance indicator expires cleanly after 60 min")
    ns.HUD.Refresh()
    eq(cBox.lockBlock:IsShown(), false, "lockBlock hides cleanly once unreset indicator expires")

    -- Scenario C: CHAT_MSG_MONEY inside instance counts as activity & ZONE_CHANGED reconciles exit immediately
    env.state.inInstance = true
    env.state.instanceType = "party"
    env.state.instanceID = 209
    env.state.instanceName = "Zul'Farrak"
    env.FireEvent("ZONE_CHANGED")
    eq(ns.Lockouts.GetCurrentInstance() ~= nil, true, "ZONE_CHANGED reconciles missed instance entry")
    env.FireEvent("CHAT_MSG_MONEY", "You loot 1 Gold, 20 Silver, 0 Copper")
    eq(select(2, ns.Lockouts.GetSlots()), 1, "CHAT_MSG_MONEY inside instance records lockout slot")
    env.state.inInstance = false
    env.state.instanceType = "none"
    env.FireEvent("ZONE_CHANGED")
    eq(ns.Lockouts.GetCurrentInstance(), nil, "ZONE_CHANGED reconciles missed instance exit")
    eq(cBox.resetBtn._disabled, false, "Reset enabled immediately after ZONE_CHANGED exit reconcile")

    -- Scenario D: Drop Toast layout (18px prominent item name, vertically centered below kicker beside icon)
    ns.HUD.ShowDropAlert({
        name = "Destiny",
        quality = 4,
        icon = 135293,
        qty = 1,
        totalValue = 4130000,
        source = "ATR",
    })
    local toast = env.HIVEFarmDropToast
    assert(toast and toast:IsShown(), "Drop toast shown")
    eq(toast.name._font[2], 18, "Drop toast item name uses prominent 18px size")
    assert(tostring(toast.name._font[1]):find("SemiBold", 1, true) ~= nil, "Drop toast item name uses SemiBold font")
    eq(toast.name:GetText(), "Destiny", "Drop toast shows item name")
    eq(#toast.name._points, 1, "Drop toast item name uses single clean TOPLEFT anchor (no competing BOTTOMRIGHT)")
    local np = toast.name._points[1]
    eq(np[1], "LEFT", "Drop toast name stands level with the icon")
    eq(np[3], "RIGHT", "Drop toast name vertically anchored to iconBox RIGHT midline")
    assert(toast.name._width >= 140, "Drop toast name width dynamically sized with headroom")
    toast.anim:Finish()
end)

test("Highlight drop alert reliability: stopped session, NaowhForever, TSM DBMarket fallback, Forever loot formats, async load & toast anti-deadlock", function()
    -- Scenario A: Standalone Highlight Drop alert while session is Ready (not running),
    -- priced via NaowhForever.AuctionPrice (e.g. Pattern: Timbermaw Tunic ~60g)
    local env, ns = boot({ now = 1700300000, locale = "deDE" })
    local tunicLink = "|cnIQ4:|Hitem:252893::::::::60:::::::|h[Muster: Tunika der Holzschlundfeste]|h|r"
    env.state.items[252893] = {
        id = 252893,
        name = "Muster: Tunika der Holzschlundfeste",
        link = tunicLink,
        quality = 4,
        icon = 134939,
        sellPrice = 15000, -- 1g 50s vendor
        classID = 9,
        subClassID = 1,
        bindType = 0,
    }
    local naowhPrice = 600000 -- 60g
    local naowhAt = env.state.now - 3600
    env.NaowhForever = {
        AuctionPrice = function(id)
            if id == 252893 then return naowhPrice, naowhAt end
            return nil
        end,
    }
    eq(ns.Prices.IsAvailable("naowh"), true, "NaowhForever price source detected")
    eq(ns.db.session.running, false, "session starts calmly Ready (not running)")

    -- Loot drop while session is Ready -> Highlight Drop toast fires, session stays untouched
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tunicLink .. ".")
    local toast = env.HIVEFarmDropToast
    assert(toast and toast:IsShown(), "Highlight drop toast shown even when GPH session is Ready")
    eq(toast.name:GetText(), "Muster: Tunika der Holzschlundfeste", "toast displays dropped recipe name")
    eq(toast.val:GetText(), "57g 00s", "toast displays net AH value (60g - 5% cut)")
    eq(ns.db.session.running, false, "standalone drop alert does not start GPH session")
    eq(ns.db.session.itemCopper, 0, "standalone drop alert does not mutate session itemCopper")
    eq(next(ns.db.session.items), nil, "standalone drop alert does not add item to session")
    toast.anim:Finish()

    -- Pushed item (e.g. bought on AH / collected from mail / quest) while stopped MUST NEVER fire toast
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Gegenstand: " .. tunicLink .. ".")
    eq(toast:IsShown(), false, "pushed item while session is stopped never triggers highlight drop alert")

    -- Permanent vendor override suppresses standalone highlight drop alert too
    ns.Prices.ToggleVendorOverride(252893)
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tunicLink .. ".")
    eq(toast:IsShown(), false, "vendor override suppresses standalone highlight drop alert")
    ns.Prices.ToggleVendorOverride(252893)

    -- dropAlert = false suppresses standalone highlight drop alert
    ns.db.hud.dropAlert = false
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tunicLink .. ".")
    eq(toast:IsShown(), false, "disabling dropAlert suppresses standalone toast")
    ns.db.hud.dropAlert = true

    -- NaowhForever staleness check & AUCTION_HOUSE_CLOSED cache invalidation
    naowhAt = env.state.now - (3 * 86400) -- 3 days old (>= default 2 staleDays)
    naowhPrice = 750000
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    local vNF, srcNF, isAHNF, staleNF = ns.Prices.Evaluate(tunicLink, 252893)
    eq(srcNF, "NF", "source tag is NF")
    eq(isAHNF, true, "NaowhForever evaluated as AH price")
    eq(staleNF, true, "old NaowhForever scan timestamp flagged stale")
    eq(vNF, 712500, "AUCTION_HOUSE_CLOSED invalidated cache and picked up new 75g price (-5% cut)")

    -- SavedVariables keep every source in order, even if only the vendor is available.
    local legacyDB = {
        schema = 3,
        prices = {
            priority = { "tsm", "auctionator", "auctioneer", "aux", "vendor" },
            enabled = { tsm = true, auctionator = true, auctioneer = true, aux = true, vendor = true },
        },
    }
    local envU, nsU = boot({ now = 1700300000, locale = "enUS", savedDB = legacyDB })
    eq(#nsU.db.prices.priority, 9, "upgraded priority list has 9 sources")
    eq(nsU.db.prices.priority[5], "naowh", "upgrade inserts naowh before vendor")
    eq(nsU.db.prices.priority[6], "goldwright", "upgrade inserts goldwright before vendor")
    eq(nsU.db.prices.priority[7], "ahdb", "upgrade inserts ahdb before vendor")
    eq(nsU.db.prices.priority[8], "bbb", "broker inserted before vendor")
    eq(nsU.db.prices.priority[9], "vendor", "vendor remains last fallback")
    nsU.Window.Show("prices")
    local pPage
    for i = 1, #envU.state.frames do
        if envU.state.frames[i].srcRows and envU.state.frames[i].tsmSeg then
            pPage = envU.state.frames[i]
            break
        end
    end
    assert(pPage ~= nil and #pPage.srcRows == 1, "the vendor needs only one row")
    eq(pPage.srcRows[1]._key, "vendor", "without a price addon only the vendor has a row")

    -- Scenario C: TSM DBMinBuyout nil -> falls back to DBMarket; explicit DBRegionSaleAvg stays strict
    local envT, nsT = boot({ now = 1700300000, locale = "enUS" })
    envT.state.items[252893] = {
        id = 252893,
        name = "Pattern: Timbermaw Tunic",
        link = "|cnIQ4:|Hitem:252893::::::::60:::::::|h[Pattern: Timbermaw Tunic]|h|r",
        quality = 4,
        icon = 134939,
        sellPrice = 15000,
        classID = 9,
        subClassID = 1,
        bindType = 0,
    }
    envT.TSM_API = {
        ToItemString = function() return "i:252893" end,
        IsCustomPriceValid = function() return true end,
        GetCustomPriceValue = function(src)
            if src == "DBMinBuyout" then return nil end
            if src == "DBMarket" then return 600000 end
            return nil
        end,
    }
    local vTSM, srcTSM = nsT.Prices.Evaluate(envT.state.items[252893].link, 252893)
    eq(srcTSM, "TSM", "DBMinBuyout nil falls back to DBMarket in TSM")
    eq(vTSM, 570000, "TSM DBMarket fallback values recipe at 57g net")
    nsT.db.prices.tsmSource = "DBRegionSaleAvg"
    nsT.Prices.InvalidateCache()
    local vReg, srcReg = nsT.Prices.Evaluate(envT.state.items[252893].link, 252893)
    eq(srcReg, "VND", "explicit DBRegionSaleAvg does not silently override to DBMarket")
    eq(vReg, 15000, "explicit unavailable TSM source falls through to vendor")

    -- Scenario D: Forever 16001 loot formats (bonus roll, bare |Hitem:, plain [Name], reversed %2$d %1$s)
    local envL, nsL = boot({ now = 1700300000, locale = "enUS" })
    envL.state.items[252893] = envT.state.items[252893]
    envL.NaowhForever = { AuctionPrice = function(id) return id == 252893 and 600000 or nil end }
    local bareLink = "|Hitem:252893::::::::60:::::::|h[Pattern: Timbermaw Tunic]|h"
    local pLink, pID, pQty, pPushed = nsL.Tracker.ParseSelfLoot("You receive bonus loot: " .. bareLink .. ".")
    eq(pID, 252893, "bonus roll with bare |Hitem: link parsed")
    eq(pQty, 1, "bonus roll single qty = 1")
    eq(pPushed, false, "bonus roll treated as genuine loot, not pushed")
    assert(pLink == bareLink, "bare link preserved")

    local plainLink, plainID = nsL.Tracker.ParseSelfLoot("You receive loot: [Pattern: Timbermaw Tunic].")
    eq(plainID, 252893, "plain [Item Name] without hyperlink resolved via GetItemInfoInstant")
    eq(plainLink, "item:252893", "plain name normalized to item:<id>")

    local otherLink = nsL.Tracker.ParseSelfLoot("Spinnerbait receives loot: " .. bareLink .. ".")
    eq(otherLink, nil, "other player's loot still ignored")

    -- Reversed positional multiple format (%2$d before %1$s)
    envL.LOOT_ITEM_SELF_MULTIPLE = "Looted %2$dx %1$s."
    nsL.Tracker.ResetPatterns()
    local rLink, rID, rQty = nsL.Tracker.ParseSelfLoot("Looted 3x " .. bareLink .. ".")
    eq(rID, 252893, "reversed %2$d %1$s parses itemID")
    eq(rQty, 3, "reversed %2$d %1$s parses qty")
    assert(rLink == bareLink, "reversed %2$d %1$s parses link")

    -- Scenario E: Async item load via GET_ITEM_INFO_RECEIVED (standalone + premature retry while running) + itemID fallback
    local envA, nsA = boot({ now = 1700300000, locale = "enUS" })
    envA.NaowhForever = { AuctionPrice = function(id) return id == 252893 and 600000 or nil end }
    local asyncLink = "|cnIQ4:|Hitem:252893::::::::60:::::::|h[Pattern: Timbermaw Tunic]|h|r"
    -- Item is uncached at drop time (session stopped)
    envA.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. asyncLink .. ".")
    eq(toastShown(envA), false, "uncached standalone drop waits for item metadata")
    assert(envA.state.requestedLoads[252893] == true, "C_Item.RequestLoadItemDataByID requested for uncached drop")
    -- Metadata arrives via GET_ITEM_INFO_RECEIVED
    envA.state.items[252893] = {
        id = 252893,
        name = "Pattern: Timbermaw Tunic",
        link = asyncLink,
        quality = 4,
        icon = 134939,
        sellPrice = 15000,
        classID = 9,
        subClassID = 1,
        bindType = 0,
    }
    envA.FireEvent("GET_ITEM_INFO_RECEIVED", 252893, true)
    eq(envA.HIVEFarmDropToast:IsShown(), true, "GET_ITEM_INFO_RECEIVED triggers pending standalone highlight drop toast")
    eq(envA.HIVEFarmDropToast.name:GetText(), "Pattern: Timbermaw Tunic", "async standalone toast displays recipe name")
    envA.HIVEFarmDropToast.anim:Finish()

    -- Premature ITEM_DATA_LOAD_RESULT while session running keeps pending load alive until meta really resolves
    nsA.Tracker.StartSession()
    local lateLink = "|cnIQ4:|Hitem:252894::::::::60:::::::|h[Pattern: Timbermaw Mantle]|h|r"
    envA.NaowhForever = { AuctionPrice = function(id) return id == 252894 and 650000 or nil end }
    envA.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. lateLink .. ".")
    envA.FireEvent("ITEM_DATA_LOAD_RESULT", 252894, true) -- still uncached!
    eq(toastShown(envA), false, "premature load event without meta does not drop pending toast")
    envA.state.items[252894] = {
        id = 252894,
        name = "Pattern: Timbermaw Mantle",
        link = lateLink,
        quality = 4,
        icon = 134939,
        sellPrice = 15000,
        classID = 9,
        subClassID = 1,
        bindType = 0,
    }
    envA.FireEvent("GET_ITEM_INFO_RECEIVED", 252894, true)
    eq(envA.HIVEFarmDropToast:IsShown(), true, "second load event resolves kept pending item and shows toast")
    eq(envA.HIVEFarmDropToast.name:GetText(), "Pattern: Timbermaw Mantle", "late-loaded toast shows item name")
    envA.HIVEFarmDropToast.anim:Finish()

    -- GetItemInfo fallback from link to numeric itemID when link query returns nil
    local origGetInfo = envA.C_Item.GetItemInfo
    envA.C_Item.GetItemInfo = function(q)
        if type(q) == "string" then return nil end
        return origGetInfo(q)
    end
    nsA.Prices.InvalidateCache()
    local metaFb = nsA.Prices.GetItemMeta(lateLink, 252894)
    assert(metaFb ~= nil and metaFb.name == "Pattern: Timbermaw Mantle", "GetItemMeta falls back to numeric itemID when link returns nil")
    envA.C_Item.GetItemInfo = origGetInfo

    -- Scenario F: Toast queue anti-deadlock on interrupted animation (OnStop / external Hide)
    nsA.HUD.ShowDropAlert({
        name = "First Drop",
        quality = 3,
        icon = 134939,
        qty = 1,
        totalValue = 250000,
        source = "NF",
    })
    eq(envA.HIVEFarmDropToast:IsShown(), true, "first drop toast showing")
    -- Simulate loading screen / Alt+Z interrupting animation via OnStop (no OnFinished!)
    envA.HIVEFarmDropToast.anim:Stop()
    eq(toastShown(envA), false, "OnStop hides interrupted toast and unlocks queue")
    nsA.HUD.ShowDropAlert({
        name = "Pattern: Timbermaw Tunic",
        quality = 4,
        icon = 134939,
        qty = 1,
        totalValue = 570000,
        source = "NF",
    })
    eq(envA.HIVEFarmDropToast:IsShown(), true, "subsequent drop toast shows immediately after OnStop recovery")
    eq(envA.HIVEFarmDropToast.name:GetText(), "Pattern: Timbermaw Tunic", "recovered queue displays Timbermaw Tunic")

    -- Even if frame was hidden without OnStop/OnFinished, OnHide releases dropShowing and schedules queued toast
    nsA.HUD.ShowDropAlert({
        name = "Queued After Hide",
        quality = 4,
        icon = 134939,
        qty = 1,
        totalValue = 800000,
        source = "NF",
    })
    local timersBeforeHide = #envA.state.timers
    envA.HIVEFarmDropToast:Hide()
    eq(#envA.state.timers, timersBeforeHide + 1, "external OnHide schedules queued toast recovery")
    envA.state.timers[#envA.state.timers].cb()
    eq(envA.HIVEFarmDropToast:IsShown(), true, "queued toast displays after external OnHide recovery")
    eq(envA.HIVEFarmDropToast.name:GetText(), "Queued After Hide", "OnHide recovery advances to queued drop")
    envA.HIVEFarmDropToast.anim:Finish()
end)

test("Highlight drop edge cases: paused session, UI guards, vendor-first migration, Naowh debounce, stale/failed async & forcedVendor", function()
    local env, ns = boot({ now = 1700400000, locale = "deDE" })
    local tunicLink = "|cnIQ4:|Hitem:252893::::::::60:::::::|h[Muster: Tunika der Holzschlundfeste]|h|r"
    env.state.items[252893] = {
        id = 252893,
        name = "Muster: Tunika der Holzschlundfeste",
        link = tunicLink,
        quality = 4,
        icon = 134939,
        sellPrice = 15000,
        classID = 9,
        subClassID = 1,
        bindType = 0,
    }
    local nfPrice = 600000
    env.NaowhForever = {
        AuctionPrice = function(id) return id == 252893 and nfPrice or nil end,
        AuctionPricesChanged = function() end,
    }
    -- Hook NaowhForever.AuctionPricesChanged on addon load and verify 0.3s debounce + cache invalidation
    ns.Prices.OnAddonLoaded("NaowhForever_QoL")
    local v1 = ns.Prices.Evaluate(tunicLink, 252893)
    eq(v1, 570000, "initial NaowhForever price cached at 57g net")
    nfPrice = 800000
    local timersBefore = #env.state.timers
    env.NaowhForever.AuctionPricesChanged()
    env.NaowhForever.AuctionPricesChanged()
    env.NaowhForever.AuctionPricesChanged()
    eq(#env.state.timers, timersBefore + 1, "rapid NaowhForever.AuctionPricesChanged calls debounce to a single timer")
    env.state.timers[#env.state.timers].cb()
    local v2 = ns.Prices.Evaluate(tunicLink, 252893)
    eq(v2, 760000, "debounced NaowhForever hook invalidates cache and refreshes price")

    -- Manually paused session (not Ready): genuine loot shows toast without resuming or mutating session
    ns.Tracker.StartSession()
    ns.Tracker.PauseSession()
    eq(ns.db.session.running, false, "session manually paused")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tunicLink .. ".")
    eq(env.HIVEFarmDropToast:IsShown(), true, "manually paused session still shows highlight drop toast")
    eq(ns.db.session.running, false, "manually paused session stays paused")
    eq(ns.db.session.itemCopper, 0, "manually paused session does not record loot")
    env.HIVEFarmDropToast.anim:Finish()

    -- Non-farm UI active (Merchant / Mail / AH) blocks standalone drop alerts even for non-pushed loot
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tunicLink .. ".")
    eq(toastShown(env), false, "AH open blocks standalone drop alert")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.FireEvent("MAIL_SHOW")
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. tunicLink .. ".")
    eq(toastShown(env), false, "Mail open blocks standalone drop alert")
    env.FireEvent("MAIL_CLOSED")
    env.state.now = env.state.now + 3 -- clear 1.5s blockPushedUntil

    -- Auto-paused session + isPushed: neither auto-resumes nor pops standalone toast
    ns.Tracker.StartSession()
    ns.Tracker.PauseSession("resting")
    env.state.resting = false
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Gegenstand: " .. tunicLink .. ".")
    eq(ns.db.session.running, false, "auto-paused session does not resume on pushed item")
    eq(toastShown(env), false, "auto-paused session does not toast on pushed item")

    -- Schema 6 migration pins vendor at the end and preserves vendor-only behavior by disabling sources that sat below vendor
    local vendorFirstDB = {
        schema = 3,
        prices = {
            priority = { "vendor", "tsm", "auctionator", "auctioneer", "aux" },
            enabled = { tsm = true, auctionator = true, auctioneer = true, aux = true, vendor = true },
        },
    }
    local _, nsVF = boot({ now = 1700400000, locale = "enUS", savedDB = vendorFirstDB })
    eq(nsVF.db.prices.priority[9], "vendor", "schema 6 pins vendor at last fallback")
    for _, k in ipairs({ "tsm", "auctionator", "auctioneer", "aux", "naowh", "goldwright", "ahdb", "bbb" }) do
        eq(nsVF.db.prices.enabled[k], false, k .. " disabled to preserve vendor-first choice")
    end

    -- Async standalone failure (success=false) cleans up pending entry; >60s stale standalone entry is discarded
    local envF, nsF = boot({ now = 1700400000, locale = "enUS" })
    envF.NaowhForever = { AuctionPrice = function() return 600000 end }
    local failLink = "|cnIQ4:|Hitem:252895::::::::60:::::::|h[Pattern: Missing Recipe]|h|r"
    envF.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. failLink .. ".")
    envF.FireEvent("GET_ITEM_INFO_RECEIVED", 252895, false)
    envF.state.items[252895] = {
        id = 252895, name = "Pattern: Missing Recipe", link = failLink,
        quality = 4, icon = 134939, sellPrice = 15000, classID = 9, subClassID = 1, bindType = 0,
    }
    envF.FireEvent("GET_ITEM_INFO_RECEIVED", 252895, true)
    eq(toastShown(envF), false, "failed GET_ITEM_INFO_RECEIVED cleared pending standalone alert")

    -- >60s delayed standalone metadata does not pop a belated toast minutes later
    local staleLink = "|cnIQ4:|Hitem:252896::::::::60:::::::|h[Pattern: Delayed Recipe]|h|r"
    envF.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. staleLink .. ".")
    envF.state.now = envF.state.now + 120
    envF.state.items[252896] = {
        id = 252896, name = "Pattern: Delayed Recipe", link = staleLink,
        quality = 4, icon = 134939, sellPrice = 15000, classID = 9, subClassID = 1, bindType = 0,
    }
    envF.FireEvent("GET_ITEM_INFO_RECEIVED", 252896, true)
    eq(toastShown(envF), false, "standalone alert older than 60s discarded without belated toast")

    -- forcedVendor item with pending async load clears pendingDropAlertQty once meta loads (no stale toast on untoggle)
    nsF.Tracker.StartSession()
    local fvLink = "|cnIQ4:|Hitem:252897::::::::60:::::::|h[Pattern: Forced Vendor]|h|r"
    envF.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. fvLink .. ".")
    nsF.Tracker.ForceVendorItem("item:252897:0")
    envF.state.items[252897] = {
        id = 252897, name = "Pattern: Forced Vendor", link = fvLink,
        quality = 4, icon = 134939, sellPrice = 15000, classID = 9, subClassID = 1, bindType = 0,
    }
    envF.FireEvent("ITEM_DATA_LOAD_RESULT", 252897, true)
    eq(toastShown(envF), false, "forcedVendor item does not toast on async load")
    nsF.Tracker.ToggleForceVendorItem("item:252897:0")
    eq(toastShown(envF), false, "untoggling forcedVendor later never triggers stale pendingDropAlertQty toast")
end)

-- 36. Secondary price sources (Auctioneer, Aux, legacy Auctionator, TSM Destroy DE, ATR vendor fallback), resolvedID DE & Minimap pcall safety
test("Secondary price sources, TSM Destroy DE, resolvedID fallback and Minimap GetMinimapShape pcall guard", function()
    local env, ns = boot({ now = 1700500000, locale = "enUS", enchanter = true })
    ns.db.prices.deductAHCut = false

    local oreLink = "|cffffffff|Hitem:36001::::::::60:::::::|h[Arcane Ore]|h|r"
    env.state.items[36001] = {
        id = 36001, name = "Arcane Ore", link = oreLink,
        quality = 1, icon = 134566, sellPrice = 1000, classID = 7, subClassID = 7, bindType = 0,
    }

    -- (a) Auctioneer (AucAdvanced.API.GetMarketValue)
    env.AucAdvanced = { API = { GetMarketValue = function(link) return link == oreLink and 42000 or nil end } }
    ns.Prices.InvalidateCache()
    eq(ns.Prices.IsAvailable("auctioneer"), true, "Auctioneer reported available")
    local vAuc, sAuc, ahAuc = ns.Prices.Evaluate(oreLink, 36001)
    eq(vAuc, 42000, "Auctioneer market value returned")
    eq(sAuc, "AUC", "Auctioneer source tag")
    eq(ahAuc, true, "Auctioneer marked as AH price")
    env.AucAdvanced = nil

    -- (b) Aux (aux.core.history.market_value and fallback aux.history.value)
    env.aux = { core = { history = { market_value = function(k) return k == "36001:0" and 51000 or nil end } } }
    ns.Prices.InvalidateCache()
    eq(ns.Prices.IsAvailable("aux"), true, "Aux core.history.market_value reported available")
    local vAux1, sAux1 = ns.Prices.Evaluate(oreLink, 36001)
    eq(vAux1, 51000, "Aux market_value returned for itemID:0 key")
    eq(sAux1, "AUX", "Aux source tag (market_value)")

    env.aux = { history = { value = function(k) return k == "36001:0" and 33000 or nil end } }
    ns.Prices.InvalidateCache()
    eq(ns.Prices.IsAvailable("aux"), true, "Aux history.value reported available")
    local vAux2, sAux2 = ns.Prices.Evaluate(oreLink, 36001)
    eq(vAux2, 33000, "Aux history.value fallback returned")
    eq(sAux2, "AUX", "Aux source tag (history.value)")
    env.aux = nil

    -- (c) Legacy Auctionator (Atr_GetAuctionPrice)
    env.Atr_GetAuctionPrice = function(link) return link == oreLink and 27500 or nil end
    ns.Prices.InvalidateCache()
    eq(ns.Prices.IsAvailable("auctionator"), true, "Legacy Atr_GetAuctionPrice reported available")
    local vAtrLeg, sAtrLeg = ns.Prices.Evaluate(oreLink, 36001)
    eq(vAtrLeg, 27500, "Legacy Atr_GetAuctionPrice returned")
    eq(sAtrLeg, "ATR", "Legacy Auctionator source tag")
    env.Atr_GetAuctionPrice = nil

    -- (d) Auctionator.API.v1.GetVendorPriceByItemLink fallback when GetItemInfo sellPrice == 0
    local zeroVndLink = "|cff9d9d9d|Hitem:36002::::::::60:::::::|h[Unpriced Gray]|h|r"
    env.state.items[36002] = {
        id = 36002, name = "Unpriced Gray", link = zeroVndLink,
        quality = 0, icon = 134400, sellPrice = 0, classID = 15, subClassID = 0, bindType = 0,
    }
    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function() return nil end,
                GetVendorPriceByItemLink = function(_, link) return link == zeroVndLink and 6400 or nil end,
            },
        },
    }
    ns.Prices.InvalidateCache()
    local vVndFb, sVndFb, ahVndFb = ns.Prices.Evaluate(zeroVndLink, 36002)
    eq(vVndFb, 6400, "Auctionator v1 GetVendorPriceByItemLink rescues 0-sellPrice items")
    eq(sVndFb, "VND", "Vendor fallback tagged VND")
    eq(ahVndFb, false, "Vendor fallback is not AH")
    env.Auctionator = nil

    -- (e) TSM Destroy DE + Prices.Evaluate(itemLink, nil) resolvedID fallback on slow trash BoE
    local trashBoeLink = "|cff1eff00|Hitem:36003::::::::60:::::::|h[Slow Green Boots]|h|r"
    env.state.items[36003] = {
        id = 36003, name = "Slow Green Boots", link = trashBoeLink,
        quality = 2, icon = 132535, sellPrice = 5000, classID = 4, subClassID = 2, bindType = 2,
    }
    local destroyCalls = {}
    env.TSM_API = {
        GetCustomPriceValue = function(src, itemStr)
            if src == "DBMinBuyout" and itemStr == "i:36003" then return 90000 end
            if src == "DBRegionSaleRate" and itemStr == "i:36003" then return 1 end -- 0.01 < 0.03 -> trash BoE
            if src == "Destroy" then
                destroyCalls[#destroyCalls + 1] = itemStr
                if itemStr == "i:36003" then return 18000 end
            end
            return nil
        end,
    }
    ns.Prices.InvalidateCache()
    -- Pass itemID = nil so only resolvedID (36003) enables TSM Destroy lookup (no ToItemString defined)
    local vDe, sDe, ahDe = ns.Prices.Evaluate(trashBoeLink, nil)
    eq(destroyCalls[1], "i:36003", "Trash-BoE DE lookup receives resolvedID when Evaluate is called with itemID = nil")
    eq(vDe, 18000, "TSM Destroy DE value applied for Enchanter on slow trash BoE")
    eq(sDe, "TSM-DE", "TSM Destroy DE source tag")
    eq(ahDe, false, "Trash-BoE DE value marked non-AH")
    env.TSM_API = nil

    -- (f) Minimap pcall guard when _G.GetMinimapShape throws
    env.GetMinimapShape = function() error("broken minimap addon") end
    local okRefresh, errRefresh = pcall(ns.MinimapButton.Refresh)
    eq(okRefresh, true, "MinimapButton.Refresh survives throwing GetMinimapShape: " .. tostring(errRefresh))
    eq(env.HIVEFarmMinimapButton:IsShown(), true, "Minimap button stays shown after GetMinimapShape error")
end)

-- 37. Recent runs history (runCopper + 20-entry ring buffer), voluntary chat share & Session tab Runs toggle
test("Recent runs history, accurate runCopper, voluntary chat share and Session UI controls", function()
    local env, ns = boot({ now = 1700600000, locale = "enUS", charName = "Goldmage", realm = "ForeverEU" })
    ns.db.prices.deductAHCut = false

    local clothLink = "|cffffffff|Hitem:14047::::::::60:::::::|h[Runecloth]|h|r"
    local orbLink = "|cff1eff00|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
    env.state.items[14047] = {
        id = 14047, name = "Runecloth", link = clothLink,
        quality = 1, icon = 132903, sellPrice = 400, classID = 7, subClassID = 5, bindType = 0,
    }
    env.state.items[12811] = {
        id = 12811, name = "Righteous Orb", link = orbLink,
        quality = 2, icon = 134120, sellPrice = 10000, classID = 7, subClassID = 11, bindType = 0,
    }
    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, link)
                    if link == clothLink then return 1200 end
                    if link == orbLink then return 220000 end
                    return nil
                end,
                GetAuctionAgeByItemLink = function() return 0 end,
            },
        },
    }
    ns.Prices.InvalidateCache()

    -- Fresh DB has empty runHistory and empty share state
    eq(#ns.Tracker.GetRunHistory(), 0, "fresh DB starts with empty runHistory")
    eq(ns.Tracker.CanShare(), false, "fresh DB CanShare is false")
    eq(ns.Tracker.FormatShareText("session"), nil, "empty session produces nil share text")
    eq(ns.Tracker.FormatShareText("run"), nil, "empty run produces nil share text")

    -- Running session with 0 loot (even after 5s) must NOT share a "0g/h · 0g" line
    ns.Tracker.StartSession()
    eq(ns.Tracker.CanShare(), false, "brand-new 0s/0g running session CanShare is false")
    eq(ns.Tracker.FormatShareText("session", env.state.now + 5), nil, "5s/0g running session returns nil share text")
    ns.Tracker.ResetSession(false)

    local sent = {}
    local inGuild = false
    env.IsInGuild = function() return inGuild end
    env.SendChatMessage = function(msg, chan)
        sent[#sent + 1] = { msg = msg, chan = chan }
    end

    local okEmpty = ns.Tracker.ShareSummary(nil, "session")
    eq(okEmpty, false, "ShareSummary returns false when nothing to share")
    eq(#sent, 0, "ShareSummary never sends chat message when nothing to share")

    -- (a) Active run yield tracking: raw gold + items + revaluation + removal + corpse-pause + mid-run session reset
    ns.Tracker.StartSession()
    ns.Tracker.StartRun(329, "Stratholme", env.state.now)
    env.FireEvent("CHAT_MSG_MONEY", "You loot 5 Gold, 20 Silver, 0 Copper")
    ns.Tracker.AddLootedItem(clothLink, 14047, 5)  -- 5 * 1200 = 6000
    ns.Tracker.AddLootedItem(orbLink, 12811, 1)    -- 1 * 220000 = 220000
    eq(ns.Tracker.GetRunState(env.state.now).copper, 52000 + 6000 + 220000, "runCopper sums raw gold + looted items")

    -- Force vendor on Orb -> runCopper revalues live without double counting (220000 -> 10000)
    local orbKey = ns.Tracker.ItemKey(orbLink, 12811)
    local clothKey = ns.Tracker.ItemKey(clothLink, 14047)
    ns.Tracker.ToggleForceVendorItem(orbKey)
    eq(ns.Tracker.GetRunState(env.state.now).copper, 52000 + 6000 + 10000, "runCopper reflects ForceVendor revaluation live")
    ns.Tracker.ToggleForceVendorItem(orbKey)
    eq(ns.Tracker.GetRunState(env.state.now).copper, 52000 + 6000 + 220000, "runCopper restores AH valuation cleanly")

    -- Decrement & RemoveItem update runCopper without ghost counts
    ns.Tracker.DecrementItem(clothKey, 2) -- 3 cloth left = 3600
    eq(ns.Tracker.GetRunState(env.state.now).copper, 52000 + 3600 + 220000, "DecrementItem reduces runCopper")
    ns.Tracker.RemoveItem(orbKey)
    eq(ns.Tracker.GetRunState(env.state.now).copper, 52000 + 3600, "RemoveItem removes item value from runCopper")
    ns.Tracker.AddLootedItem(orbLink, 12811, 1)
    eq(ns.Tracker.GetRunState(env.state.now).copper, 52000 + 3600 + 220000, "re-looting removed item counts once without ghost count")

    -- Corpse-paused run ignores loot until resumed
    ns.Tracker.PauseRunForCorpse(env.state.now + 100)
    ns.Tracker.AddLootedItem(clothLink, 14047, 1)
    eq(ns.Tracker.GetRunState(env.state.now + 100).copper, 52000 + 3600 + 220000, "corpse-paused run ignores loot")
    ns.Tracker.ResumeRun(env.state.now + 120)

    -- Mid-run session reset preserves earned run copper without double-counting new drops
    ns.Tracker.ResetSession(true)
    ns.Tracker.AddLootedItem(clothLink, 14047, 2) -- +2400
    eq(ns.Tracker.GetRunState(env.state.now + 120).copper, 52000 + 3600 + 220000 + 2400, "mid-run session reset freezes prior run items cleanly")

    -- Finish first Stratholme run (702s = 11:42)
    env.state.now = env.state.now + 722 -- 100s before corpse + 602s after resume = 702s
    eq(ns.Tracker.FinishRun(env.state.now), true, "first Stratholme run finishes cleanly")
    local hist1 = ns.Tracker.GetRunHistory()
    eq(#hist1, 1, "first run stored in runHistory")
    eq(hist1[1].key, "329", "history entry key")
    eq(hist1[1].instanceID, 329, "history entry instanceID")
    eq(hist1[1].name, "Stratholme", "history entry name")
    eq(hist1[1].duration, 702, "history entry duration")
    eq(hist1[1].copper, 52000 + 3600 + 220000 + 2400, "history entry copper matches exact run yield")
    eq(hist1[1].pb, 702, "history entry pb")
    eq(hist1[1].isNewPB, true, "first run marks isNewPB true")
    eq(hist1[1].char, "Goldmage", "history entry char")
    eq(hist1[1].at, env.state.now, "history entry timestamp")

    -- Short (< 30s) run is NOT recorded
    ns.Tracker.StartRun(329, "Stratholme", env.state.now)
    ns.Tracker.MarkRunActivity()
    eq(ns.Tracker.FinishRun(env.state.now + 15), false, "15s run ignored")
    eq(#ns.Tracker.GetRunHistory(), 1, "ignored run not added to runHistory")

    -- Second faster run beats PB (680s -> delta -22s, isNewPB = true)
    ns.Tracker.StartRun(329, "Stratholme", env.state.now)
    env.FireEvent("CHAT_MSG_MONEY", "You loot 18 Gold, 40 Silver, 0 Copper")
    env.state.now = env.state.now + 680
    ns.Tracker.FinishRun(env.state.now)
    local hist2 = ns.Tracker.GetRunHistory()
    eq(#hist2, 2, "second run added at index 1")
    eq(hist2[1].duration, 680, "newest run at index 1")
    eq(hist2[1].isNewPB, true, "faster run sets isNewPB")
    eq(hist2[1].delta, -22, "faster run records negative delta vs previous PB")
    eq(hist2[1].copper, 184000, "second run copper exact")

    -- Third slower run (710s -> delta +30s, isNewPB = false)
    ns.Tracker.StartRun(329, "Stratholme", env.state.now)
    env.FireEvent("CHAT_MSG_MONEY", "You loot 12 Gold, 0 Silver, 0 Copper")
    env.state.now = env.state.now + 710
    ns.Tracker.FinishRun(env.state.now)
    local hist3 = ns.Tracker.GetRunHistory()
    eq(hist3[1].isNewPB, false, "slower run sets isNewPB false")
    eq(hist3[1].pb, 680, "slower run keeps PB 680")
    eq(hist3[1].delta, 30, "slower run records +30s delta")

    -- (b) Voluntary chat share: formatting, no color codes, auto-channel priority, explicit channels, safety
    local runText = ns.Tracker.FormatShareText("run", env.state.now, hist2[1])
    assert(runText and runText:find("Stratholme: 11:20", 1, true), "run share formats name & duration: " .. tostring(runText))
    assert(runText:find("PB -0:22", 1, true), "run share includes PB delta: " .. tostring(runText))
    assert(runText:find("18g 40s", 1, true), "run share includes run gold: " .. tostring(runText))
    assert(runText:find("Lockouts", 1, true), "EN run share includes Lockouts: " .. tostring(runText))
    assert(not runText:find("|", 1, true), "share text is pure plain text (no WoW escape codes)")

    local sessText = ns.Tracker.FormatShareText("session", env.state.now)
    assert(sessText and sessText:find("HIVE Farm:", 1, true), "session share has HIVE Farm prefix: " .. tostring(sessText))
    assert(sessText:find("/h", 1, true), "session share has /h rate")
    assert(not sessText:find("|", 1, true), "session share has no WoW escape codes")

    -- Solo without guild -> local fallback only (NEVER auto-spam /say or /trade!)
    local chatBefore = #env.state.chat
    local said
    local origPrint = ns.Print
    ns.Print = function(text) said = text end
    ns.Tracker.ShareSummary(nil, "run", { name = "Zul'Farrak", duration = 600, copper = 10000 })
    eq(said, ns.L.MSG_SHARE_LOCAL_PAST, "the guild command would share the current session instead")
    ns.Tracker.ShareSummary(nil, "session")
    eq(said, ns.L.MSG_SHARE_LOCAL)
    ns.Print = origPrint
    local okSolo, chanSolo = ns.Tracker.ShareSummary(nil, "session")
    eq(okSolo, false, "solo without guild falls back to local print")
    eq(chanSolo, "LOCAL", "solo resolved channel is LOCAL")
    eq(#sent, 0, "solo never calls SendChatMessage")
    assert(#env.state.chat > chatBefore, "solo prints summary locally")

    -- Solo in guild -> still LOCAL on plain auto-click (never silently posts to guild chat!)
    inGuild = true
    local okSoloG, chanSoloG = ns.Tracker.ShareSummary(nil, "session")
    eq(okSoloG, false, "solo guild member stays LOCAL on plain auto-share")
    eq(chanSoloG, "LOCAL", "solo guild member resolved channel is LOCAL")
    eq(#sent, 0, "solo guild member plain click never calls SendChatMessage")

    -- Explicit guild share works when requested, and triggers 5s anti-double-click cooldown
    local okG, chanG = ns.Tracker.ShareSummary("guild", "session")
    eq(okG, true, "explicit guild share posts to GUILD")
    eq(chanG, "GUILD", "explicit guild channel GUILD")
    eq(sent[#sent].chan, "GUILD", "SendChatMessage received GUILD")

    local sentAfterG = #sent
    local okDup, chanDup = ns.Tracker.ShareSummary("guild", "session")
    eq(okDup, false, "immediate double-click blocked by cooldown")
    eq(chanDup, "COOLDOWN", "double-click returns COOLDOWN")
    eq(#sent, sentAfterG, "cooldown prevents duplicate SendChatMessage")

    -- Chat messaging lockdown (Forever 16001) falls back cleanly to local print
    env.state.now = env.state.now + 6
    env.C_ChatInfo.InChatMessagingLockdown = function() return true end
    local okLock, chanLock = ns.Tracker.ShareSummary("guild", "session")
    eq(okLock, false, "chat messaging lockdown blocks SendChatMessage")
    eq(chanLock, "LOCKDOWN", "chat lockdown returns LOCKDOWN")
    eq(#sent, sentAfterG, "lockdown never calls SendChatMessage")
    env.C_ChatInfo.InChatMessagingLockdown = nil

    -- In party + guild -> auto picks PARTY; explicit guild picks GUILD
    env.state.inGroup = true
    env.state.now = env.state.now + 6
    local okP, chanP = ns.Tracker.ShareSummary(nil, "session")
    eq(okP, true, "party member auto-shares to PARTY")
    eq(chanP, "PARTY", "resolved channel PARTY")
    env.state.now = env.state.now + 6
    local okExpG, chanExpG = ns.Tracker.ShareSummary("guild", "run")
    eq(okExpG, true, "explicit guild overrides party")
    eq(chanExpG, "GUILD", "explicit guild resolved GUILD")
    assert(sent[#sent].msg:find("Stratholme: 11:50", 1, true), "run share uses latest finished run")

    -- In raid -> auto picks RAID
    env.state.inRaid = true
    env.state.now = env.state.now + 6
    local okR, chanR = ns.Tracker.ShareSummary(nil, "session")
    eq(okR, true, "raid member auto-shares to RAID")
    eq(chanR, "RAID", "resolved channel RAID")

    -- Disallowed spam channel (trade) is rejected safely to local print with clear hint
    local sentBeforeTrade = #sent
    local chatBeforeTrade = #env.state.chat
    local okTrade, chanTrade = ns.Tracker.ShareSummary("trade", "session")
    eq(okTrade, false, "trade channel blocked safely")
    eq(chanTrade, "LOCAL", "trade falls back to LOCAL")
    eq(#sent, sentBeforeTrade, "trade never calls SendChatMessage")
    assert(#env.state.chat >= chatBeforeTrade + 2, "invalid channel prints local hint")

    -- Explicit /hf share slash commands (party, guild, say, run)
    env.state.now = env.state.now + 6
    ns.HandleSlash("share party")
    eq(sent[#sent].chan, "PARTY", "/hf share party posts to PARTY")
    env.state.now = env.state.now + 6
    ns.HandleSlash("share run guild")
    eq(sent[#sent].chan, "GUILD", "/hf share run guild posts to GUILD")
    assert(sent[#sent].msg:find("Stratholme:", 1, true), "/hf share run guild posts run text")
    env.state.now = env.state.now + 6
    ns.HandleSlash("share say")
    eq(sent[#sent].chan, "SAY", "/hf share say posts to SAY when explicitly requested")

    -- Throwing SendChatMessage is pcall-guarded
    env.state.now = env.state.now + 6
    env.SendChatMessage = function() error("chat locked") end
    local okErr, chanErr = ns.Tracker.ShareSummary("guild", "session")
    eq(okErr, false, "throwing SendChatMessage caught cleanly via pcall")
    eq(chanErr, "LOCAL", "pcall error falls back to LOCAL print")
    -- C_ChatInfo.SendChatMessage (Forever 16001) takes precedence when present
    local cChatSent = {}
    env.C_ChatInfo.SendChatMessage = function(msg, chan) cChatSent[#cChatSent + 1] = { msg = msg, chan = chan } end
    local okCChat, chanCChat = ns.Tracker.ShareSummary("guild", "session")
    eq(okCChat, true, "C_ChatInfo.SendChatMessage succeeds when present")
    eq(chanCChat, "GUILD", "C_ChatInfo.SendChatMessage receives GUILD")
    eq(#cChatSent, 1, "C_ChatInfo.SendChatMessage called once")
    env.C_ChatInfo.SendChatMessage = nil
    env.SendChatMessage = function(msg, chan) sent[#sent + 1] = { msg = msg, chan = chan } end

    -- (c) Ring buffer cap at 20 entries + ClearRunHistory
    for i = 1, 23 do
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        ns.Tracker.MarkRunActivity()
        env.state.now = env.state.now + 600 + i
        ns.Tracker.FinishRun(env.state.now)
    end
    local capped = ns.Tracker.GetRunHistory()
    eq(#capped, 20, "runHistory strictly capped at 20 entries")
    eq(capped[1].duration, 623, "newest run stays at index 1 after ring-buffer wrap")
    eq(capped[20].duration, 604, "oldest surviving run is index 20")

    -- (d) Window Session UI: shareBtn visibility, Runs Best/Recent toggle, row click-to-share & combat safety
    ns.Window.Show("session")
    eq(env.HIVEFarmWindow.shareBtn:IsShown(), true, "shareBtn shown on Session tab")
    eq(env.HIVEFarmWindow.statusPill:IsShown(), false, "statusPill hidden on Session tab")
    local sentBeforeBtn = #sent
    env.state.now = env.state.now + 6
    env.HIVEFarmWindow.shareBtn:Click("LeftButton")
    eq(#sent, sentBeforeBtn + 1, "clicking shareBtn sends session summary")
    eq(sent[#sent].chan, "RAID", "shareBtn left-click uses auto channel")
    env.state.now = env.state.now + 6
    env.state.shiftDown = true
    env.HIVEFarmWindow.shareBtn:Click("LeftButton")
    eq(sent[#sent].chan, "GUILD", "shareBtn Shift-click prefers GUILD")
    env.state.shiftDown = false
    env.state.now = env.state.now + 6
    env.HIVEFarmWindow.shareBtn:Click("RightButton")
    assert(sent[#sent].msg:find("Zul'Farrak:", 1, true), "shareBtn right-click shares last run")

    ns.Window.SetRunsView("recent")
    ns.Window.SelectTab("stats")
    eq(env.HIVEFarmWindow.shareBtn:IsShown(), false, "shareBtn hidden on Stats tab")
    eq(env.HIVEFarmWindow.statusPill:IsShown(), true, "statusPill shown on Stats tab")
    ns.Window.SelectTab("session")
    eq(env.HIVEFarmWindow.shareBtn:IsShown(), true, "shareBtn returns on Session tab")

    -- Combat lockdown safety on Runs view toggle & Refresh
    env.state.combat = true
    local okCombat, errCombat = pcall(function()
        ns.Window.SetRunsView("best")
        ns.Window.SetRunsView("recent")
        ns.Window.Refresh()
    end)
    env.state.combat = false
    eq(okCombat, true, "Runs toggle and Refresh stay taint-free in combat: " .. tostring(errCombat))

    ns.Tracker.ClearRunHistory()
    eq(#ns.Tracker.GetRunHistory(), 0, "ClearRunHistory empties runHistory")

    -- (e) deDE localization check for share text
    local envDE, nsDE = boot({ now = 1700600000, locale = "deDE" })
    nsDE.Tracker.StartSession()
    nsDE.Tracker.StartRun(429, "Düsterbruch", envDE.state.now)
    envDE.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 9 Gold, 50 Silber, 0 Kupfer.")
    envDE.state.now = envDE.state.now + 780
    nsDE.Tracker.FinishRun(envDE.state.now)
    local deRunTxt = nsDE.Tracker.FormatShareText("run", envDE.state.now)
    assert(deRunTxt and deRunTxt:find("Düsterbruch: 13:00 (PB)", 1, true), "deDE run share localized cleanly: " .. tostring(deRunTxt))
    assert(deRunTxt:find("9g 50s", 1, true), "deDE run share includes gold")
    assert(deRunTxt:find("Instanzen", 1, true), "deDE run share uses Instanzen")
end)

-- ===========================================================================
-- 38. auxForever (AuxForeverAPI), Goldwright (GoldwrightAPI v3), Forever 1.60.1
--     Disenchant fallback & 7-source priority migration
-- ===========================================================================
test("auxForever (AuxForeverAPI + stale + legacy fallback), GoldwrightAPI v3 + callbacks + DE, Forever 1.60.1 DE table & migration", function()
    -- Helper: wrap C_Item.GetItemInfo so tests can control per-item itemLevel cleanly
    local function wrapIlvl(env)
        local orig = env.C_Item.GetItemInfo
        env.C_Item.GetItemInfo = function(q)
            local a, b, c, d, e, f, g, h, i, j, k, l, m, n = orig(q)
            if not a then return nil end
            local id = type(q) == "number" and q or (type(q) == "string" and tonumber(q:match("item:(%d+)")))
            local rec = id and env.state.items[id]
            if rec and rec.ilvl ~= nil then d = rec.ilvl end
            return a, b, c, d, e, f, g, h, i, j, k, l, m, n
        end
    end

    -- (a) AuxForeverAPI: IsReady, GetLatestPrice/GetUsualPrice + stale + pcall + Legacy aux fallback
    do
        local env, ns = boot({ now = 1700600000, locale = "enUS" })
        ns.db.prices.deductAHCut = false
        local herbLink = "|cffffffff|Hitem:13468::::::::60:::::::|h[Black Lotus]|h|r"
        env.state.items[13468] = {
            id = 13468, name = "Black Lotus", link = herbLink,
            quality = 1, icon = 134207, sellPrice = 5000, classID = 7, subClassID = 9, bindType = 0,
        }

        -- Real auxForever creates empty _G.aux = {} without aux.core.history
        local auxReady = false
        local latestP, latestAge = 450000, 0
        local usualP, usualAge = 420000, 1
        local latestThrows = false
        env.aux = {}
        env.AuxForeverAPI = {
            version = 1,
            IsReady = function() return auxReady end,
            GetLatestPrice = function()
                if latestThrows then error("aux latest boom") end
                return latestP, latestAge
            end,
            GetUsualPrice = function() return usualP, usualAge end,
        }
        eq(ns.Prices.IsAvailable("aux"), false, "AuxForeverAPI.IsReady() == false hides aux even when _G.aux = {} exists")
        eq(ns.Prices.IsInstalled("aux"), true)

        auxReady = true
        eq(ns.Prices.IsAvailable("aux"), true, "AuxForeverAPI.IsReady() == true reports aux available")
        local updatedCount = 0
        ns.On("PRICES_UPDATED", function() updatedCount = updatedCount + 1 end)
        ns.Prices.OnAddonLoaded("auxForever")
        ns.Prices.OnAddonLoaded("auxForever_AppData")
        eq(updatedCount, 2, "OnAddonLoaded reacts to both auxForever and auxForever_AppData")

        -- Fresh latest price wins over usual
        local v1, s1, ah1, st1 = ns.Prices.Evaluate(herbLink, 13468)
        eq(v1, 450000, "AuxForeverAPI fresh GetLatestPrice used")
        eq(s1, "AUX", "AuxForeverAPI source tag AUX")
        eq(ah1, true, "AuxForeverAPI marked AH")
        eq(st1, false, "age 0 is not stale")

        -- Stale latest (>= 2d) falls back to fresh usual price
        latestAge = 3
        usualAge = 1
        ns.Prices.InvalidateCache()
        local v2, s2, _, st2 = ns.Prices.Evaluate(herbLink, 13468)
        eq(v2, 420000, "stale GetLatestPrice falls back to fresh GetUsualPrice")
        eq(s2, "AUX", "usual fallback keeps AUX tag")
        eq(st2, false, "fresh usual price not flagged stale")

        -- Both stale -> returns usual with stale = true
        usualAge = 4
        ns.Prices.InvalidateCache()
        local v3, _, _, st3 = ns.Prices.Evaluate(herbLink, 13468)
        eq(v3, 420000, "stale GetUsualPrice returned when both are stale")
        eq(st3, true, "age >= staleDays sets stale = true")

        -- Usual nil while latest stale -> returns stale latest
        usualP = nil
        ns.Prices.InvalidateCache()
        local v4, _, _, st4 = ns.Prices.Evaluate(herbLink, 13468)
        eq(v4, 450000, "stale latest used when usual is nil")
        eq(st4, true, "stale latest preserves stale flag")

        -- Throwing GetLatestPrice is pcall-isolated and falls back to GetUsualPrice
        latestThrows = true
        usualP, usualAge = 410000, 0
        ns.Prices.InvalidateCache()
        local v5, s5, _, st5 = ns.Prices.Evaluate(herbLink, 13468)
        eq(v5, 410000, "pcall isolates throwing GetLatestPrice and falls back to GetUsualPrice")
        eq(s5, "AUX", "pcall fallback keeps AUX tag")
        eq(st5, false, "fresh usual after throwing latest is not stale")

        -- Legacy aux-addon fallback still works when AuxForeverAPI is absent
        env.AuxForeverAPI = nil
        env.aux = { core = { history = { market_value = function(k) return k == "13468:0" and 390000 or nil end } } }
        ns.Prices.InvalidateCache()
        eq(ns.Prices.IsAvailable("aux"), true, "legacy aux.core.history remains supported")
        local vLeg, sLeg = ns.Prices.Evaluate(herbLink, 13468)
        eq(vLeg, 390000, "legacy aux market_value returned")
        eq(sLeg, "AUX", "legacy aux tag AUX")
    end

    -- (b) GoldwrightAPI (v3): IsReady, GetPriceInfo (normal/market/min + stale), GetPrice fallback,
    --     debounced READY / PRICES_CHANGED callbacks & direct GW-DE
    do
        local env, ns = boot({ now = 1700600000, locale = "enUS", enchanter = true })
        ns.db.prices.deductAHCut = false
        local lotusLink = "|cffffffff|Hitem:13468::::::::60:::::::|h[Black Lotus]|h|r"
        local bopLink = "|cff0070dd|Hitem:37001::::::::60:::::::|h[Crypt Stalker Boots]|h|r"
        env.state.items[13468] = {
            id = 13468, name = "Black Lotus", link = lotusLink,
            quality = 1, icon = 134207, sellPrice = 5000, classID = 7, subClassID = 9, bindType = 0,
        }
        env.state.items[37001] = {
            id = 37001, name = "Crypt Stalker Boots", link = bopLink,
            quality = 3, icon = 132535, sellPrice = 15000, classID = 4, subClassID = 3, bindType = 1,
        }

        local gwReady = false
        local gwInfo = { normal = 520000, market = 500000, min = 480000, time = env.state.now - 3600 }
        local gwDirectPrice = 470000
        local gwDePrice = 44000
        local gwCallbacks = {}
        env.GoldwrightAPI = {
            version = 3,
            IsReady = function() return gwReady end,
            GetPriceInfo = function(q)
                if q == lotusLink or q == 13468 then return gwInfo end
                return nil
            end,
            GetPrice = function(q, kind)
                if kind == "disenchant" and (q == bopLink or q == 37001) then return gwDePrice end
                if q == lotusLink or q == 13468 then return gwDirectPrice end
                return nil
            end,
            RegisterCallback = function(ev, fn) gwCallbacks[ev] = fn end,
        }
        eq(ns.Prices.IsAvailable("goldwright"), false, "Goldwright unavailable while IsReady() == false")
        eq(ns.Prices.IsInstalled("goldwright"), true, "loaded without prices yet, it stays in the list")
        gwReady = true
        eq(ns.Prices.IsAvailable("goldwright"), true, "Goldwright available once IsReady() == true")

        ns.Prices.OnAddonLoaded("Goldwright")
        assert(type(gwCallbacks.READY) == "function", "Goldwright READY callback registered")
        assert(type(gwCallbacks.PRICES_CHANGED) == "function", "Goldwright PRICES_CHANGED callback registered")

        -- Fresh normal price from GetPriceInfo
        local v1, s1, ah1, st1 = ns.Prices.Evaluate(lotusLink, 13468)
        eq(v1, 520000, "Goldwright uses info.normal")
        eq(s1, "GW", "Goldwright source tag GW")
        eq(ah1, true, "Goldwright marked AH")
        eq(st1, false, "1h-old Goldwright data is fresh")

        -- Fallback to market, then min, then GetPrice(item, 'normal'), plus stale timestamp check
        gwInfo = { market = 505000, min = 480000, time = env.state.now - (3 * 86400) }
        ns.Prices.InvalidateCache()
        local v2, _, _, st2 = ns.Prices.Evaluate(lotusLink, 13468)
        eq(v2, 505000, "Goldwright falls back to info.market when info.normal is nil")
        eq(st2, true, "3d-old Goldwright info.time flagged stale")

        gwInfo = { min = 480000, time = env.state.now - 100 }
        ns.Prices.InvalidateCache()
        local v3, _, _, st3 = ns.Prices.Evaluate(lotusLink, 13468)
        eq(v3, 480000, "Goldwright falls back to info.min")
        eq(st3, false, "fresh info.min not stale")

        gwInfo = nil
        ns.Prices.InvalidateCache()
        local v4, s4 = ns.Prices.Evaluate(lotusLink, 13468)
        eq(v4, 470000, "Goldwright falls back to GetPrice(item, 'normal') when GetPriceInfo returns nil")
        eq(s4, "GW", "GetPrice fallback keeps GW tag")

        -- Debounced callback invalidates cache and refreshes value
        gwDirectPrice = 550000
        local timersBefore = #env.state.timers
        gwCallbacks.PRICES_CHANGED()
        gwCallbacks.PRICES_CHANGED()
        gwCallbacks.READY()
        eq(#env.state.timers, timersBefore + 1, "rapid Goldwright callbacks debounce to one timer")
        env.state.timers[#env.state.timers].cb()
        local v5 = ns.Prices.Evaluate(lotusLink, 13468)
        eq(v5, 550000, "debounced Goldwright callback invalidates cache and picks up new price")

        -- Direct Goldwright disenchant API (GW-DE) on BoP + 5% AH cut toggle
        local bv, bs, bAH = ns.Prices.Evaluate(bopLink, 37001)
        eq(bv, 44000, "BoP uses Goldwright direct disenchant price")
        eq(bs, "GW-DE", "Goldwright DE tag is GW-DE")
        eq(bAH, false, "BoP DE never marked AH")

        ns.db.prices.deductAHCut = true
        ns.Prices.InvalidateCache()
        local bvCut = ns.Prices.Evaluate(bopLink, 37001)
        eq(bvCut, math.floor(44000 * 0.95 + 0.5), "GW-DE respects 5% AH cut")

        -- Disabling Goldwright skips both AH and direct GW-DE
        ns.Prices.SetEnabled("goldwright", false)
        local bvOff, bsOff = ns.Prices.Evaluate(bopLink, 37001)
        eq(bvOff, 15000, "disabling goldwright falls back to vendor when no other source exists")
        eq(bsOff, "VND", "disabled goldwright uses VND")
    end

    -- (c) Universal Forever 1.60.1 Disenchant fallback without TSM/Auctionator (NaowhForever, auxForever, Auctioneer)
    do
        local env, ns = boot({ now = 1700600000, locale = "enUS", enchanter = true })
        wrapIlvl(env)
        ns.db.prices.deductAHCut = false

        local arm58 = "|cff1eff00|Hitem:37101::::::::60:::::::|h[Felcloth Gloves]|h|r"
        local wep58 = "|cff1eff00|Hitem:37102::::::::60:::::::|h[Thorium Broadsword]|h|r"
        local arm12 = "|cff1eff00|Hitem:37103::::::::60:::::::|h[Apprentice Boots]|h|r"
        local arm23 = "|cff1eff00|Hitem:37104::::::::60:::::::|h[Scribe Bracers]|h|r"
        local arm63 = "|cff1eff00|Hitem:37105::::::::60:::::::|h[High-Ilvl Greaves]|h|r"
        local rare58 = "|cff0070dd|Hitem:37106::::::::60:::::::|h[Baron's Cape]|h|r"
        local rare63 = "|cff0070dd|Hitem:37107::::::::60:::::::|h[Raid-Tier Dagger]|h|r"
        local epic60 = "|cffa335ee|Hitem:37108::::::::60:::::::|h[Epic Blade]|h|r"
        local common60 = "|cffffffff|Hitem:37109::::::::60:::::::|h[White Sword]|h|r"
        local tradeMat = "|cff1eff00|Hitem:37110::::::::60:::::::|h[Green Ore]|h|r"
        local lowIlvl = "|cff1eff00|Hitem:37111::::::::60:::::::|h[Starter Belt]|h|r"
        local staleBoe = "|cff1eff00|Hitem:37112::::::::60:::::::|h[Stale Green Legs]|h|r"

        env.state.items[37101] = { id = 37101, name = "Felcloth Gloves", link = arm58, quality = 2, ilvl = 58, icon = 132950, sellPrice = 8000, classID = 4, bindType = 2 }
        env.state.items[37102] = { id = 37102, name = "Thorium Broadsword", link = wep58, quality = 2, ilvl = 58, icon = 135320, sellPrice = 12000, classID = 2, bindType = 2 }
        env.state.items[37103] = { id = 37103, name = "Apprentice Boots", link = arm12, quality = 2, ilvl = 12, icon = 132535, sellPrice = 200, classID = 4, bindType = 2 }
        env.state.items[37104] = { id = 37104, name = "Scribe Bracers", link = arm23, quality = 2, ilvl = 23, icon = 132600, sellPrice = 500, classID = 4, bindType = 2 }
        env.state.items[37105] = { id = 37105, name = "High-Ilvl Greaves", link = arm63, quality = 2, ilvl = 63, icon = 132535, sellPrice = 10000, classID = 4, bindType = 2 }
        env.state.items[37106] = { id = 37106, name = "Baron's Cape", link = rare58, quality = 3, ilvl = 58, icon = 133765, sellPrice = 15000, classID = 4, bindType = 1 }
        env.state.items[37107] = { id = 37107, name = "Raid-Tier Dagger", link = rare63, quality = 3, ilvl = 63, icon = 135641, sellPrice = 20000, classID = 2, bindType = 1 }
        env.state.items[37108] = { id = 37108, name = "Epic Blade", link = epic60, quality = 4, ilvl = 60, icon = 135320, sellPrice = 30000, classID = 2, bindType = 1 }
        env.state.items[37109] = { id = 37109, name = "White Sword", link = common60, quality = 1, ilvl = 60, icon = 135320, sellPrice = 5000, classID = 2, bindType = 0 }
        env.state.items[37110] = { id = 37110, name = "Green Ore", link = tradeMat, quality = 2, ilvl = 60, icon = 134566, sellPrice = 500, classID = 7, bindType = 0 }
        env.state.items[37111] = { id = 37111, name = "Starter Belt", link = lowIlvl, quality = 2, ilvl = 4, icon = 132502, sellPrice = 100, classID = 4, bindType = 2 }
        env.state.items[37112] = { id = 37112, name = "Stale Green Legs", link = staleBoe, quality = 2, ilvl = 58, icon = 134580, sellPrice = 10000, classID = 4, bindType = 2 }

        -- Verify GetItemMeta captures itemLevel (4th return of GetItemInfo)
        local m58 = ns.Prices.GetItemMeta(arm58, 37101)
        eq(m58.itemLevel, 58, "GetItemMeta records itemLevel from GetItemInfo")

        -- Zero AH sources installed -> NEVER invent DE value from vendor prices
        local noDeVal, noDeSrc = ns.Prices.GetDisenchantValue(arm58, 37101)
        eq(noDeVal, nil, "DE fallback returns nil when 0 AH sources are available")
        eq(noDeSrc, nil, "DE fallback source is nil without AH data")

        -- Pure NaowhForever user (NO TSM, NO Auctionator, NO Goldwright!)
        local matPrices = {
            [10940] = 1000,   -- Strange Dust: 10s
            [10938] = 2000,   -- Lesser Magic Essence: 20s
            [10998] = 4000,   -- Lesser Astral Essence: 40s
            [10978] = 6000,   -- Small Glimmering Shard: 60s
            [16204] = 8000,   -- Illusion Dust: 80s
            [16203] = 40000,  -- Greater Eternal Essence: 4g
            [14344] = 50000,  -- Large Brilliant Shard: 5g
            [20725] = 200000, -- Nexus Crystal: 20g
        }
        env.NaowhForever = {
            AuctionPrice = function(id)
                if matPrices[id] then return matPrices[id], env.state.now end
                if id == 37101 then return 9000, env.state.now end
                return nil
            end,
        }
        ns.Prices.InvalidateCache()

        -- 56-60 Uncommon Armor: 1.125*8000 + 0.30*40000 + 0.05*50000 = 9000 + 12000 + 2500 = 23500
        local vArm58, sArm58 = ns.Prices.GetDisenchantValue(arm58, 37101)
        eq(vArm58, 23500, "Uncommon Armor ilvl 58 Forever DE value via NaowhForever")
        eq(sArm58, "NF-DE", "NaowhForever DE fallback tagged NF-DE")

        -- 56-60 Uncommon Weapon: 1.125*40000 + 0.33*8000 + 0.03*50000 = 45000 + 2640 + 1500 = 49140
        local vWep58, sWep58 = ns.Prices.GetDisenchantValue(wep58, 37102)
        eq(vWep58, 49140, "Uncommon Weapon ilvl 58 Forever DE value (essence-heavy) via NaowhForever")
        eq(sWep58, "NF-DE", "Weapon DE fallback tagged NF-DE")

        -- Low/mid/high brackets: ilvl 12 (1.2*1000 + 0.3*2000 = 1800), ilvl 23 (3.75*1000 + 0.225*4000 + 0.1*6000 = 5250),
        -- ilvl 63 (2.625*8000 + 0.5*40000 + 0.05*50000 = 43500)
        eq(ns.Prices.GetDisenchantValue(arm12, 37103), 1800, "ilvl 5-15 Armor bracket exact")
        eq(ns.Prices.GetDisenchantValue(arm23, 37104), 5250, "ilvl 21-25 Armor bracket exact (uses Lesser Astral 10998)")
        eq(ns.Prices.GetDisenchantValue(arm63, 37105), 43500, "ilvl 61+ Armor bracket exact")

        -- BoP Rare ilvl 58 evaluated directly via Prices.Evaluate with 5% AH cut: 50000 * 0.95 = 47500 > 15000 vendor
        ns.db.prices.deductAHCut = true
        ns.Prices.InvalidateCache()
        local bVal, bSrc, bAH = ns.Prices.Evaluate(rare58, 37106)
        eq(bVal, 47500, "BoP Rare ilvl 58 uses NF-DE with 5% AH cut")
        eq(bSrc, "NF-DE", "BoP Rare source tag is NF-DE")
        eq(bAH, false, "BoP Rare DE never marked AH")
        ns.db.prices.deductAHCut = false

        -- Protected / non-disenchantable classes return nil
        eq(ns.Prices.GetDisenchantValue(epic60, 37108), nil, "Epic gear excluded from DE fallback")
        eq(ns.Prices.GetDisenchantValue(common60, 37109), nil, "Common gear excluded from DE fallback")
        eq(ns.Prices.GetDisenchantValue(tradeMat, 37110), nil, "Non-gear trade good excluded from DE fallback")
        eq(ns.Prices.GetDisenchantValue(lowIlvl, 37111), nil, "ilvl < 5 excluded from DE fallback")

        -- Partial material pricing: if secondary shard is unpriced, conservatively sum only priced mats
        matPrices[14344] = nil
        local vPart, sPart = ns.Prices.GetDisenchantValue(arm58, 37101)
        eq(vPart, 21000, "missing secondary mat conservatively omitted (9000 + 12000 = 21000)")
        eq(sPart, "NF-DE", "partial mat pricing keeps NF-DE tag")
        matPrices[14344] = 50000

        -- Smart 1-Click Disenchant queue works end-to-end for pure NaowhForever Enchanter!
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 37101, stackCount = 1, hyperlink = arm58, isBound = false }
        env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. arm58 .. ".")
        env.FireEvent("BAG_UPDATE_DELAYED")
        local deQ = ns.Disenchant.GetQueue()
        eq(#deQ, 1, "Enchanter with pure NaowhForever gets 1-click DE candidate without TSM/Auctionator")
        eq(deQ[1].deValue, 23500, "DE queue uses Forever table value")

        -- Verify Session tab renders NF-DE badge as Arcane DE chip with readable tooltip source
        env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. rare58 .. ".")
        ns.Window.Show("session")
        local sessPage
        for i = 1, #env.state.frames do
            if env.state.frames[i].lootRows and env.state.frames[i].pbRows then sessPage = env.state.frames[i]; break end
        end
        assert(sessPage ~= nil, "session page built")
        local foundRareRow
        for i = 1, #sessPage.lootRows do
            local r = sessPage.lootRows[i]
            if r._entry and r._entry.id == 37106 then foundRareRow = r; break end
        end
        assert(foundRareRow ~= nil, "BoP Rare row visible in Session tab")
        eq(foundRareRow._badgeTxt, "DE", "NF-DE renders unified DE chip")
        eq(foundRareRow._tipSrc, "Disenchant · NaowhForever", "NF-DE tooltip resolves source name")

        -- Pure auxForever user: Rare ilvl 63 (0.995*50000 + 0.005*200000 = 49750 + 1000 = 50750) + Trash-BoE DE
        env.NaowhForever = nil
        env.AuxForeverAPI = {
            IsReady = function() return true end,
            GetLatestPrice = function(q)
                if q == 14344 then return 50000, 0 end
                if q == 20725 then return 200000, 0 end
                if q == 16204 then return 8000, 0 end
                if q == 16203 then return 40000, 0 end
                if q == staleBoe or q == 37112 then return 90000, 5 end -- stale BoE (5d >= 2d)
                return nil
            end,
        }
        ns.Prices.InvalidateCache()
        local vR63, sR63 = ns.Prices.GetDisenchantValue(rare63, 37107)
        eq(vR63, 50750, "Rare ilvl 63 Forever DE (99.5% LBS + 0.5% Nexus) via AuxForeverAPI")
        eq(sR63, "AUX-DE", "AuxForeverAPI DE fallback tagged AUX-DE")

        local vStale, sStale, ahStale, flStale = ns.Prices.Evaluate(staleBoe, 37112)
        eq(vStale, 23500, "Enchanter stale Trash-BoE falls back to AUX-DE value")
        eq(sStale, "AUX-DE", "Trash-BoE DE source tag is AUX-DE")
        eq(ahStale, false, "Trash-BoE DE not counted as AH")
        eq(flStale, true, "stale flag preserved on stale Trash-BoE")

        -- Pure Auctioneer user: DE fallback tagged AUC-DE
        env.AuxForeverAPI = nil
        env.AucAdvanced = {
            API = {
                GetMarketValue = function(link)
                    if link == "item:14344" then return 50000 end
                    return nil
                end,
            },
        }
        ns.Prices.InvalidateCache()
        local vAucDe, sAucDe = ns.Prices.GetDisenchantValue(rare58, 37106)
        eq(vAucDe, 50000, "Auctioneer material price fuels Forever DE fallback")
        eq(sAucDe, "AUC-DE", "Auctioneer DE fallback tagged AUC-DE")
    end

    -- (d) sanitizePriority migration: 6/7/8-source -> 9-source & fresh default order
    do
        local _, nsFresh = boot({ locale = "enUS" })
        eq(#nsFresh.db.prices.priority, 9, "fresh default priority has 9 sources")
        eq(nsFresh.db.prices.priority[1], "tsm", "fresh #1 tsm")
        eq(nsFresh.db.prices.priority[2], "auctionator", "fresh #2 auctionator")
        eq(nsFresh.db.prices.priority[3], "naowh", "fresh #3 naowh")
        eq(nsFresh.db.prices.priority[4], "goldwright", "fresh #4 goldwright")
        eq(nsFresh.db.prices.priority[5], "ahdb", "fresh #5 ahdb")
        eq(nsFresh.db.prices.priority[6], "auctioneer", "fresh #6 auctioneer")
        eq(nsFresh.db.prices.priority[7], "aux", "fresh #7 aux")
        eq(nsFresh.db.prices.priority[8], "bbb", "broker inserted before vendor")
        eq(nsFresh.db.prices.priority[9], "vendor", "fresh #9 vendor")
        eq(nsFresh.db.prices.enabled.goldwright, true, "goldwright enabled by default")
        eq(nsFresh.db.prices.enabled.ahdb, true, "ahdb enabled by default")

        local v096DB = {
            schema = 3,
            prices = {
                priority = { "tsm", "auctionator", "naowh", "auctioneer", "aux", "vendor" },
                enabled = { tsm = true, auctionator = true, naowh = true, auctioneer = true, aux = true, vendor = true },
            },
        }
        local _, nsMig = boot({ locale = "enUS", savedDB = v096DB })
        eq(#nsMig.db.prices.priority, 9, "0.9.6 DB migrated to 9 sources")
        eq(nsMig.db.prices.priority[6], "goldwright", "goldwright inserted right before vendor")
        eq(nsMig.db.prices.priority[7], "ahdb", "ahdb inserted right before vendor")
        eq(nsMig.db.prices.priority[8], "bbb", "broker inserted before vendor")
        eq(nsMig.db.prices.priority[9], "vendor", "vendor stays last fallback")
        eq(nsMig.db.prices.enabled.goldwright, true, "migrated DB enables goldwright by default")
        eq(nsMig.db.prices.enabled.ahdb, true, "migrated DB enables ahdb by default")

        local v113DB = {
            schema = 3,
            prices = {
                priority = { "tsm", "auctionator", "naowh", "goldwright", "auctioneer", "aux", "vendor" },
                enabled = { tsm = true, auctionator = true, naowh = true, goldwright = true, auctioneer = true, aux = true, vendor = true },
            },
        }
        local _, nsMig113 = boot({ locale = "enUS", savedDB = v113DB })
        eq(#nsMig113.db.prices.priority, 9, "1.1.3 DB migrated to 9 sources")
        eq(nsMig113.db.prices.priority[7], "ahdb", "1.1.3 migration inserts ahdb right before vendor")
        eq(nsMig113.db.prices.priority[8], "bbb", "broker inserted before vendor")
        eq(nsMig113.db.prices.priority[9], "vendor", "1.1.3 migration keeps vendor last")
        eq(nsMig113.db.prices.enabled.ahdb, true, "1.1.3 migration enables ahdb by default")
    end
end)

-- ===========================================================================
-- 39. All-9-sources cascade layout guard (no overlap with TSM row), vendor DE
--     stop and run.char preservation across alt login
-- ===========================================================================
test("All-9-sources cascade fits cleanly above TSM label (EN + deDE), vendor stops DE lookup & run.char persists", function()
    -- (a) Prices tab with all 9 sources active simultaneously in EN and deDE
    for _, loc in ipairs({ "enUS", "deDE" }) do
        local env, ns = boot({ locale = loc })
        env.BootyBayBrokerAPI = { VERSION = 1, GetItemPrice = function() end }
        env.TSM_API = { GetCustomPriceValue = function() return nil end, IsCustomPriceValid = function() return true end }
        env.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return nil end } } }
        env.NaowhForever = { AuctionPrice = function() return nil end }
        env.GoldwrightAPI = { IsReady = function() return true end, GetPrice = function() return nil end }
        env.AuctionDB = {
            sv = { houses = {} },
            SavedHouse = function() return nil end,
            LastPrice = function() return nil end,
            PlayerHouse = function() return "Alliance" end,
        }
        env.AucAdvanced = { API = { GetMarketValue = function() return nil end } }
        env.AuxForeverAPI = { IsReady = function() return true end, GetLatestPrice = function() return nil end, GetUsualPrice = function() return nil end }
        ns.Prices.InvalidateCache()
        ns.Window.Show("prices")
        ns.Window.Refresh()

        local pricesPage
        for i = 1, #env.state.frames do
            if env.state.frames[i].srcRows and env.state.frames[i].tsmLbl then
                pricesPage = env.state.frames[i]
                break
            end
        end
        assert(pricesPage, loc .. ": pricesPage with srcRows and tsmLbl found")
        local shown = {}
        for i = 1, 9 do shown[pricesPage.srcRows[i].name:GetText()] = i end
        for _, name in ipairs({ "TradeSkillMaster", "Auctionator", "NaowhForever", "Auctioneer", "BootyBayBroker", "auxForever", "Goldwright", ns.L.SRC_AHDB, ns.L.SRC_VENDOR }) do
            assert(shown[name], loc .. ": the ordered list names " .. name)
        end
        eq(pricesPage.srcRows[1].rank:GetText(), "1")

        local function topOffsetY(w)
            local pt = w._points and w._points[1]
            if not pt then return nil end
            -- SetPoint("TOPLEFT", x, y) -> pt[3]; SetPoint("TOPLEFT", rel, relPt, x, y) -> pt[5]
            return tonumber(pt[#pt])
        end
        local lastRow = pricesPage.srcRows[9]
        assert(lastRow, loc .. ": 9th price source row exists")
        local lastRowBottom = math.abs(assert(topOffsetY(lastRow), loc .. ": row 9 Y anchor missing")) + lastRow:GetHeight()
            + math.abs(topOffsetY(pricesPage.srcBox))
        local tsmY = math.abs(assert(topOffsetY(pricesPage.tsmLbl), loc .. ": tsmLbl Y anchor missing"))
        assert(lastRowBottom < tsmY,
            ("%s: row 9 bottom (%d) stays strictly above tsmLbl (%d)"):format(loc, lastRowBottom, tsmY))
    end

    -- (b) Moving vendor above AH sources stops both direct DE and Forever DE fallback
    do
        local env, ns = boot({ locale = "enUS" })
        local itemLink = "|cff1eff00|Hitem:39100::::::::60:::::::|h[Test Green]|h|r"
        env.state.items[39100] = {
            id = 39100, name = "Test Green", link = itemLink,
            quality = 2, sellPrice = 5000, classID = 4, subClassID = 1, bindType = 2,
        }
        local origInfo = env.C_Item.GetItemInfo
        env.C_Item.GetItemInfo = function(q)
            local a, b, c, d, e, f, g, h, i, j, k, l, m, n = origInfo(q)
            if a and tostring(q):find("39100", 1, true) then d = 58 end
            return a, b, c, d, e, f, g, h, i, j, k, l, m, n
        end
        env.GoldwrightAPI = {
            IsReady = function() return true end,
            GetPrice = function(_, kind) return kind == "disenchant" and 30000 or 20000 end,
        }
        env.NaowhForever = { AuctionPrice = function() return 25000, env.state.now end }
        ns.db.prices.priority = { "vendor", "goldwright", "naowh", "tsm", "auctionator", "auctioneer", "aux" }
        ns.Prices.InvalidateCache()
        local deVal = ns.Prices.GetDisenchantValue(itemLink, 39100)
        eq(deVal, nil, "vendor placed above AH sources stops DE lookup cleanly")
    end

    -- (c) run.char stays on the character who started the run even if an alt finishes it on login
    do
        local env, ns = boot({ now = 1700700000, locale = "enUS", charName = "Mainmage", realm = "ForeverEU" })
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(329, "Stratholme", env.state.now)
        ns.Tracker.MarkRunActivity()
        env.state.now = env.state.now + 720
        env.UnitName = function() return "Bankalt" end
        ns.Tracker.FinishRun(env.state.now)
        local hist = ns.Tracker.GetRunHistory()
        eq(#hist, 1, "run recorded across char switch")
        eq(hist[1].char, "Mainmage", "run history preserves starting character name instead of alt")
    end

    -- (d) Non-enchanter 1-click merchant sell includes BoP gear valued via NF-DE / GW-DE / AUX-DE
    --     (while Enchanters keep it protected for the Disenchant slot)
    for _, mode in ipairs({
        { tag = "NF-DE", setup = function(env)
            env.NaowhForever = { AuctionPrice = function(id) return id == 14344 and 40000 or nil, env.state.now end }
        end },
        { tag = "GW-DE", setup = function(env)
            env.GoldwrightAPI = {
                IsReady = function() return true end,
                GetPrice = function(_, kind) return kind == "disenchant" and 40000 or nil end,
            }
        end },
        { tag = "AUX-DE", setup = function(env)
            env.AuxForeverAPI = {
                IsReady = function() return true end,
                GetLatestPrice = function(q)
                    return tostring(q):find("14344", 1, true) and 40000 or nil, 0
                end,
            }
        end },
    }) do
        for _, isEnch in ipairs({ false, true }) do
            local env, ns = boot({ now = 1700800000, locale = "enUS", enchanter = isEnch })
            ns.db.prices.deductAHCut = false
            local bopBlue = "|cff0070dd|Hitem:39200::::::::60:::::::|h[Boss Drop Chest]|h|r"
            env.state.items[39200] = {
                id = 39200, name = "Boss Drop Chest", link = bopBlue,
                quality = 3, sellPrice = 15000, classID = 4, subClassID = 1, bindType = 1,
            }
            local origInfo = env.C_Item.GetItemInfo
            env.C_Item.GetItemInfo = function(q)
                local a, b, c, d, e, f, g, h, i, j, k, l, m, n = origInfo(q)
                if a and tostring(q):find("39200", 1, true) then d = 58 end
                return a, b, c, d, e, f, g, h, i, j, k, l, m, n
            end
            mode.setup(env)
            ns.Prices.InvalidateCache()
            env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
            ns.Tracker.StartSession()
            env.state.bags[0].items[1] = { itemID = 39200, stackCount = 1, hyperlink = bopBlue, isBound = true }
            env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. bopBlue .. ".")
            env.FireEvent("BAG_UPDATE_DELAYED")

            local _, src = ns.Prices.Evaluate(bopBlue, 39200)
            local mCands = ns.BagActions.ScanMerchant()
            if isEnch then
                eq(src, mode.tag, mode.tag .. " (Enchanter): BoP evaluated with expected DE tag")
                eq(#mCands, 0, mode.tag .. ": Enchanter keeps BoP drop out of merchant sell for DE slot")
                eq(#ns.Disenchant.GetQueue(), 1, mode.tag .. ": Enchanter gets BoP drop in DE queue")
            else
                eq(src, "VND", mode.tag .. " (Non-Enchanter): BoP honestly valued at vendor price")
                eq(#mCands, 1, mode.tag .. ": Non-Enchanter sells BoP drop at merchant")
                -- Also verify BagActions still sells legacy/persisted *-DE tagged BoP entries for Non-Enchanters
                local itKey = ns.Tracker.ItemKey(bopBlue, 39200)
                ns.db.session.items[itKey].source = mode.tag
                local mLegacy = ns.BagActions.ScanMerchant()
                eq(#mLegacy, 1, mode.tag .. ": Non-Enchanter sells BoP drop even if tagged " .. mode.tag)
                ns.Tracker.ResetSession(false)
                local postCands = ns.BagActions.ScanMerchant()
                eq(#postCands, 1, mode.tag .. ": Non-Enchanter BoP drop stays sellable after session reset")
            end
        end
    end
end)

test("Demonic Rune proxy valuation: default off, full Dark Rune buy price (no 5% cut), minQuality bypass, live revalue and merchant safety", function()
    local env, ns = boot()
    local demonicLink = "|cffffffff|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r"
    local darkLink = "|cffffffff|Hitem:20520::::::::60:::::::|h[Dark Rune]|h|r"
    env.state.items[12662] = {
        id = 12662, name = "Demonic Rune", link = demonicLink,
        quality = 1, sellPrice = 0, classID = 0, subClassID = 0, bindType = 1,
    }
    env.state.items[20520] = {
        id = 20520, name = "Dark Rune", link = darkLink,
        quality = 1, sellPrice = 0, classID = 0, subClassID = 0, bindType = 0,
    }
    env.Auctionator = {
        API = {
            v1 = {
                GetAuctionPriceByItemLink = function(_, link)
                    if link == darkLink then return 90000 end
                end,
                GetAuctionPriceByItemID = function(_, id)
                    if id == 20520 then return 90000 end
                end,
                GetAuctionAgeByItemLink = function(_, link)
                    if link == darkLink then return 0 end
                end,
                GetAuctionAgeByItemID = function(_, id)
                    if id == 20520 then return 0 end
                end,
            },
        },
    }
    ns.Prices.InvalidateCache()

    -- Default is OFF: soulbound Demonic Rune stays at vendor (0g) and respects minQuality.
    eq(ns.db.prices.demonicRuneAsDarkRune, false, "default demonicRuneAsDarkRune is false")
    eq(ns.db.prices.deductAHCut, true, "AH cut default is on")
    local vOff, srcOff, isAHOff, _, _, _, qOff = ns.Prices.Evaluate(demonicLink, 12662)
    eq(vOff, 0, "default off values Demonic Rune at 0c")
    eq(srcOff, "VND", "default off source is VND")
    eq(isAHOff, false, "default off isAH is false")
    eq(qOff.saleValue, 0, "saleValue stays 0")

    ns.db.prices.minQuality = 2 -- Uncommon+
    ns.Tracker.StartSession()
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. demonicLink .. ".")
    local stOff = ns.Tracker.GetStats()
    eq(stOff.ahEstCopper, 0, "off + Uncommon+ filters Demonic Rune")
    eq(stOff.demonicRuneCount, 0, "off + Uncommon+ counts 0 demonic runes")

    -- Turn ON: full 9g Dark Rune buy price (NOT 8g 55s after 5% cut!), bypasses minQuality=2.
    ns.db.prices.demonicRuneAsDarkRune = true
    ns.Prices.InvalidateCache()
    local vOn, srcOn, isAHOn, _, _, _, qOn = ns.Prices.Evaluate(demonicLink, 12662)
    eq(vOn, 90000, "full gross Dark Rune buy price (no 5% seller cut)")
    eq(srcOn, "ATR", "uses active AH source tag")
    eq(isAHOn, true, "counts as AH estimate")
    eq(qOn.saleValue, 0, "saleValue stays vendor (0c)")
    eq(qOn.proxyItemID, 20520, "records Dark Rune proxy itemID")

    env.state.bags[0] = { slots = 16, bagType = 0, items = {
        [1] = { itemID = 12662, stackCount = 3, hyperlink = demonicLink, isBound = true },
    } }
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. demonicLink .. " x3.")
    env.FireEvent("BAG_UPDATE_DELAYED")
    local stOn = ns.Tracker.GetStats()
    eq(stOn.ahEstCopper, 270000, "3x Demonic Rune = 27g in ahEstCopper even under Uncommon+ filter")
    eq(stOn.confirmed, 0, "Demonic Runes never inflate safe/confirmed gold")
    eq(stOn.demonicRuneCount, 3, "tracks 3 valued Demonic Runes")
    eq(stOn.demonicRuneCopper, 270000, "tracks 27g Demonic Rune portion")
    eq(#ns.BagActions.ScanMerchant(), 0, "Demonic Runes are never offered to sell at merchant")

    -- Manual left-click (forcedVendor) zeroes out session value and clears tooltip breakdown.
    local key = ns.Tracker.LootKey(demonicLink, 12662)
    ns.Tracker.ToggleForceVendorItem(key)
    local stForced = ns.Tracker.GetStats()
    eq(stForced.ahEstCopper, 0, "forcedVendor clears Demonic Rune AH estimate")
    eq(stForced.demonicRuneCount, 0, "forcedVendor removes rune from breakdown")
    eq(stForced.demonicRuneCopper, 0, "forcedVendor zeroes rune copper")
    ns.Tracker.ToggleForceVendorItem(key)
    eq(ns.Tracker.GetStats().demonicRuneCopper, 270000, "restoring estimate brings back rune breakdown")

    -- Toggling setting back OFF live-revalues session back to 0g.
    ns.db.prices.demonicRuneAsDarkRune = false
    ns.Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    local stBackOff = ns.Tracker.GetStats()
    eq(stBackOff.ahEstCopper, 0, "turning toggle off revalues session runes to 0g")
    eq(stBackOff.demonicRuneCount, 0, "turning toggle off clears demonicRuneCount")
    eq(stBackOff.demonicRuneCopper, 0, "turning toggle off clears demonicRuneCopper")

    -- Turning back ON live-revalues existing session runes immediately.
    ns.db.prices.demonicRuneAsDarkRune = true
    ns.Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    eq(ns.Tracker.GetStats().demonicRuneCopper, 270000, "turning toggle back on restores live value")

    -- No AH price for Dark Rune -> clean fallback to 0g / VND.
    env.Auctionator = nil
    ns.Prices.InvalidateCache()
    ns.Emit("PRICES_UPDATED")
    local vMiss, srcMiss, isAHMiss = ns.Prices.Evaluate(demonicLink, 12662)
    eq(vMiss, 0, "missing Dark Rune AH price falls back to 0c")
    eq(srcMiss, "VND", "missing Dark Rune AH price falls back to VND")
    eq(isAHMiss, false, "missing Dark Rune AH price is not AH")
    eq(ns.Tracker.GetStats().demonicRuneCount, 0, "fallback clears demonicRuneCount")
end)

test("Demonic Rune async item load bypasses minQuality and resolves deferred run/cold Dark Rune link", function()
    local env, ns = boot()
    local demonicLink = "|cffffffff|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r"
    local darkLink = "|cffffffff|Hitem:20520::::::::60:::::::|h[Dark Rune]|h|r"
    -- Link-only source (Auctioneer) needs Dark Rune link once loaded.
    env.AucAdvanced = {
        API = {
            GetMarketValue = function(link)
                if link == darkLink then return 80000 end
            end,
        },
    }
    ns.db.prices.demonicRuneAsDarkRune = true
    ns.db.prices.minQuality = 3 -- Rare+
    ns.Prices.InvalidateCache()
    ns.Tracker.StartSession()

    -- Neither 12662 nor 20520 is cached yet when looted.
    env.FireEvent("CHAT_MSG_LOOT", "Ihr erhaltet Beute: " .. demonicLink .. " x2.")
    eq(ns.Tracker.GetStats().pendingCount, 2, "uncached Demonic Rune waits for item metadata")

    -- First Demonic Rune metadata arrives (quality 1 < minQuality 3, still kept because proxy is on).
    env.state.items[12662] = {
        id = 12662, name = "Demonic Rune", link = demonicLink,
        quality = 1, sellPrice = 0, classID = 0, subClassID = 0, bindType = 1,
    }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 12662, true)
    eq(ns.Tracker.GetStats().pendingCount, 0, "Demonic Rune resolved and kept despite Rare+ filter")
    eq(ns.Tracker.GetStats().ahEstCopper, 0, "link-only source still 0g before Dark Rune link loads")

    -- Dark Rune metadata arrives -> triggers proxy refresh and values the 2 Demonic Runes at 16g.
    env.state.items[20520] = {
        id = 20520, name = "Dark Rune", link = darkLink,
        quality = 1, sellPrice = 0, classID = 0, subClassID = 0, bindType = 0,
    }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 20520, true)
    local st = ns.Tracker.GetStats()
    eq(st.ahEstCopper, 160000, "Dark Rune cache load triggers revalue for link-only AH source")
    eq(st.demonicRuneCount, 2, "counts both Demonic Runes after Dark Rune load")
    eq(st.demonicRuneCopper, 160000, "tracks 16g Demonic Rune value")
end)

-- ===========================================================================
-- Zul'Farrak sword combine (Sang'thraze + Jang'thraze -> Sul'thraze the Lasher)
-- ===========================================================================
local registerSulthrazeItems = dofile("tests/sulthraze.lua")

test("Sul'thraze combine replaces both ZF swords with higher-value epic in session, zone, run and queues", function()
    for _, locale in ipairs({ "deDE", "enUS" }) do
        local env, ns = boot({ now = 1700700000, locale = locale })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance = true
        env.state.instanceType = "party"
        env.state.instanceID = 209
        env.state.instanceName = "Zul'Farrak"
        env.state.zone = "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)

        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-1-0-sang" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-1-0-jang" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.Tracker.GetStats().vendorCopper, 26383 + 27403, locale .. ": both ZF swords counted before combine")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 26383 + 27403, locale .. ": active ZF run includes both swords")

        -- Cast Call of Sul'thraze (11654) -> bags swap + LOOT_ITEM_CREATED_SELF fires
        env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-Sul-1", 11654)
        env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-Sul-1", 11654)
        env.state.now = env.state.now + 10
        env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Sul-1", 11654)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        env.state.bags[0].items[1] = nil
        env.state.bags[0].items[2] = nil
        env.state.bags[0].items[3] = { itemID = 9372, stackCount = 1, hyperlink = sulLink, quality = 4, isBound = true, guid = "Item-1-0-sul" }
        env.FireEvent("BAG_UPDATE_DELAYED")

        local st = ns.Tracker.GetStats()
        eq(st.vendorCopper, 63136, locale .. ": session value upgraded to Sul'thraze 6g 31s 36c")
        eq(st.itemCopper, 63136, locale .. ": itemCopper matches Sul'thraze without keeping individual swords")
        eq(ns.db.session.items[ns.Tracker.LootKey(sangLink, 9379)], nil, locale .. ": Sang'thraze removed from session")
        eq(ns.db.session.items[ns.Tracker.LootKey(jangLink, 11086)], nil, locale .. ": Jang'thraze removed from session")
        local sulEntry = ns.db.session.items[ns.Tracker.LootKey(sulLink, 9372)]
        assert(sulEntry and sulEntry.count == 1, locale .. ": Sul'thraze tracked with count 1")
        eq(sulEntry.zoneCounts["inst:209"], 1, locale .. ": Sul'thraze attributed to Zul'Farrak zone")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 63136, locale .. ": active ZF run upgraded to Sul'thraze")
        eq(#ns.db.session.recent, 1, locale .. ": recent list replaced both swords with Sul'thraze")
        eq(ns.db.session.recent[1].name, "Sul'thraze the Lasher", locale .. ": recent entry shows Sul'thraze")

        -- Freshly combined Sul'thraze is offered at the vendor, while never appearing in the DE queue
        local cands = ns.BagActions.ScanMerchant()
        eq(#cands, 1, locale .. ": freshly combined Sul'thraze is offered in merchant vendor loot")
        eq(cands[1].id, 9372, locale .. ": merchant candidate is Sul'thraze")
        eq(cands[1].totalValue, 63136, locale .. ": merchant value matches Sul'thraze 6g 31s 36c")
        local deQ = ns.Disenchant.GetQueue()
        eq(#deQ, 0, locale .. ": Epic Sul'thraze is never queued for disenchant")

        -- Duplicate PUSHED or CREATED message must not double-count Sul'thraze
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_PUSHED_SELF:format(sulLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        eq(ns.Tracker.GetStats().vendorCopper, 63136, locale .. ": duplicate combine chat messages do not double-count")
    end
end)

test("Sul'thraze combine handles PUSHED-only, spell+bag fallback without chat, and bag-before-chat ordering", function()
    -- (a) LOOT_ITEM_PUSHED_SELF without prior spell event, even after BAG_UPDATE_DELAYED cleared approved GUIDs
    do
        local env, ns = boot({ now = 1700701000, locale = "enUS" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)

        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-1-0-s1" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-1-0-j1" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Bags update BEFORE chat arrives (approved GUIDs for the two swords are already pruned)
        env.state.bags[0].items[1] = nil
        env.state.bags[0].items[2] = nil
        env.state.bags[0].items[3] = { itemID = 9372, stackCount = 1, hyperlink = sulLink, quality = 4, isBound = true, guid = "Item-1-0-e1" }
        env.FireEvent("BAG_UPDATE_DELAYED")
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_PUSHED_SELF:format(sulLink))

        eq(ns.Tracker.GetStats().vendorCopper, 63136, "PUSHED combine works even after BAG_UPDATE_DELAYED pruned GUIDs")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 63136, "run value updates via reconstructed recent origin")
    end

    -- (b) Spell 11654 + BAG_UPDATE_DELAYED fallback without any CHAT_MSG_LOOT (and late chat deduplicated)
    do
        local env, ns = boot({ now = 1700702000, locale = "deDE" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)

        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-1-0-s2" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-1-0-j2" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Interrupted cast does nothing
        env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-Abort", 11654)
        env.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-Abort", 11654)
        eq(ns.Tracker.GetStats().vendorCopper, 26383 + 27403, "interrupted Call of Sul'thraze keeps both swords")

        -- Completed cast settles on BAG_UPDATE_DELAYED even with zero chat message
        env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-OK", 11654)
        env.state.now = env.state.now + 10
        env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-OK", 11654)
        env.state.bags[0].items[1] = nil
        env.state.bags[0].items[2] = nil
        env.state.bags[0].items[3] = { itemID = 9372, stackCount = 1, hyperlink = sulLink, quality = 4, isBound = true, guid = "Item-1-0-e2" }
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.Tracker.GetStats().vendorCopper, 63136, "spell+bag fallback settles Sul'thraze without chat line")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 63136, "spell+bag fallback preserves active ZF run attribution")

        -- Late CREATED chat message arriving right after BAG_UPDATE_DELAYED must not double-count
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        eq(ns.Tracker.GetStats().vendorCopper, 63136, "late CREATED chat line is deduplicated after bag settlement")
    end
end)

test("Sul'thraze combine works while paused in town at merchant and respects multi-run attribution", function()
    -- (a) Combine in Gadgetzan while auto-paused (resting) with Merchant open -> stays paused, credited to ZF
    do
        local env, ns = boot({ now = 1700703000, locale = "deDE" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        ns.db.hud.autoPauseIdle = true
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        env.state.zone = "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)

        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.state.now = env.state.now + 300
        ns.Tracker.FinishRun(env.state.now)

        -- Move to Gadgetzan (resting -> auto-pause) and open merchant
        env.state.inInstance, env.state.instanceType, env.state.instanceID = false, "none", 0
        env.state.zone = "Tanaris"
        env.state.resting = true
        ns.Tracker.CheckIdleAutoPause()
        eq(ns.db.session.running, false, "session auto-paused in resting town")
        eq(ns.db.session.autoPauseReason, "resting", "autoPauseReason is resting")

        env.FireEvent("MERCHANT_SHOW")
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))

        eq(ns.db.session.running, false, "combining in town keeps session paused")
        eq(ns.Tracker.GetStats().vendorCopper, 63136, "town combine updates session value to Sul'thraze")
        local sulEntry = ns.db.session.items[ns.Tracker.LootKey(sulLink, 9372)]
        assert(sulEntry and sulEntry.zoneCounts["inst:209"] == 1, "town combine keeps Zul'Farrak zone attribution")
        eq(sulEntry.zoneCounts["zone:Tanaris"], nil, "town combine does not credit Tanaris")
    end

    -- (b) Swords dropped in Run #1, combined during empty Run #2 -> Run #2 stays 0g and inactive
    do
        local env, ns = boot({ now = 1700704000, locale = "enUS" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.state.now = env.state.now + 240
        ns.Tracker.FinishRun(env.state.now)

        env.state.now = env.state.now + 30
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))

        eq(ns.Tracker.GetStats().vendorCopper, 63136, "session updates to Sul'thraze when combining Run 1 drops in Run 2")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 0, "empty Run 2 is not inflated by Run 1 combine")
        eq(ns.db.run.hadActivity, false, "combining items in bags does not mark dungeon activity")
    end

    -- (c) Sang'thraze dropped in Run #1, Jang'thraze in active Run #2 -> combine credits active Run #2
    do
        local env, ns = boot({ now = 1700705000, locale = "enUS" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.state.now = env.state.now + 240
        ns.Tracker.FinishRun(env.state.now)

        env.state.now = env.state.now + 30
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))

        eq(ns.Tracker.GetStats().vendorCopper, 63136, "cross-run combine upgrades session total cleanly")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 63136, "cross-run combine credits active run holding the new sword")
    end
end)

test("Ordinary crafting, pre-existing/partial swords, sold copies, and other characters are never miscounted", function()
    -- (a) Ordinary crafting (LOOT_ITEM_CREATED_SELF / _MULTIPLE) is ignored completely
    do
        local env, ns = boot({ now = 1700706000, locale = "enUS" })
        local bandageLink = "|cffffffff|Hitem:14530::::::::60:::::::|h[Heavy Runecloth Bandage]|h|r"
        env.state.items[14530] = {
            id = 14530, name = "Heavy Runecloth Bandage", link = bandageLink,
            quality = 1, icon = 133685, sellPrice = 4000, classID = 0, subClassID = 7, bindType = 0,
        }
        ns.db.hud.dropAlert = true
        ns.db.hud.dropAlertGold = 1
        local alerts = 0
        ns.On("BIG_DROP", function() alerts = alerts + 1 end)

        -- While Ready/Idle: no standalone alert, no session mutation
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF_MULTIPLE:format(bandageLink, 5))
        eq(alerts, 0, "ordinary crafting never triggers standalone drop alert")

        -- While Running: ignored completely
        ns.Tracker.StartSession()
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(bandageLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF_MULTIPLE:format(bandageLink, 5))
        eq(ns.Tracker.GetStats().vendorCopper, 0, "ordinary crafting never inflates session GPH")
        eq(next(ns.db.session.items), nil, "ordinary crafted items are not added to session")
    end

    -- (b) Pre-existing swords (0 of 2 or 1 of 2 in session) and sold copies must not inflate GPH
    do
        local env, ns = boot({ now = 1700707000, locale = "enUS" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        ns.Tracker.StartSession()

        -- 0 of 2 in session
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_PUSHED_SELF:format(sulLink))
        eq(ns.Tracker.GetStats().vendorCopper, 0, "combining pre-existing swords never adds Sul'thraze")

        -- Only 1 of 2 in session (Sang'thraze only)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_PUSHED_SELF:format(sulLink))
        eq(ns.Tracker.GetStats().vendorCopper, 26383, "partial combine does not pull pre-existing second sword into GPH")
        eq(ns.db.session.items[ns.Tracker.LootKey(sulLink, 9372)], nil, "partial combine does not add Sul'thraze")

        -- Second sword looted, then Sang'thraze already marked sold -> LootedCount == 0 -> must not consume sold sword
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        local sangEntry = ns.db.session.items[ns.Tracker.LootKey(sangLink, 9379)]
        sangEntry.soldCount = 1
        sangEntry.soldCopper = 26383
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        eq(ns.db.session.items[ns.Tracker.LootKey(sulLink, 9372)], nil, "already-sold sword cannot satisfy combine recipe")
    end

    -- (c) Different character in shared session cannot consume another character's ZF swords
    do
        local envA, nsA = boot({ now = 1700708000, locale = "enUS", player = "PaladinA", playerGUID = "Player-1-000000AA" })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(envA)
        nsA.Tracker.StartSession()
        envA.FireEvent("CHAT_MSG_LOOT", envA.LOOT_ITEM_SELF:format(sangLink))
        envA.FireEvent("CHAT_MSG_LOOT", envA.LOOT_ITEM_SELF:format(jangLink))
        local savedDB = envA.HIVEFarmDB

        local envB, nsB = boot({ now = 1700708060, locale = "enUS", player = "WarriorB", playerGUID = "Player-1-000000BB", savedDB = savedDB })
        registerSulthrazeItems(envB)
        envB.FireEvent("CHAT_MSG_LOOT", envB.LOOT_ITEM_CREATED_SELF:format(sulLink))

        eq(nsB.Tracker.GetStats().vendorCopper, 26383 + 27403, "other character cannot consume PaladinA's ZF swords")
        eq(nsB.db.session.items[nsB.Tracker.LootKey(sulLink, 9372)], nil, "other character combine does not swap PaladinA's drops")
    end
end)

test("Guided HUD combine flow: Equip -> 30s cooldown countdown -> Combine (/use 16) + merchant hold & combat safety", function()
    for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
        local env, ns = boot({ now = 1700710000, locale = locale, class = "PALADIN", level = 60 })
        ns.HUD.SetShown(true)
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)

        -- Loot both ZF swords
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-1-0-sang-hud" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-1-0-jang-hud" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Stage 1: Equip sword (+93s 50c)
        local act1 = ns.BagActions.GetHudAction()
        assert(act1 and act1.kind == "combine", locale .. ": HUD offers combine action")
        eq(act1.item.stage, "equip", locale .. ": stage 1 is equip")
        eq(act1.item.gain, 9350, locale .. ": combine gain is 93s 50c")
        eq(act1.spec.macro, "/use 0 2", locale .. ": stage 1 equips Jang'thraze from exact bag/slot")
        eq(act1.spec.disabled, false, locale .. ": stage 1 button enabled")
        eq(ns.BagActions.CanCombine(act1.item), true, locale .. ": CanCombine approves stage 1 equip")
        local btn = env.HIVEFarmHUDDisenchantBtn
        assert(btn and btn:IsShown(), locale .. ": HUD secure overlay shown for combine")
        eq(btn.spellIco:GetTexture(), 135350, locale .. ": Sul'thraze icon during equip")
        eq(btn:GetAttribute("type1"), "macro", locale .. ": secure button armed as macro")
        eq(btn:GetAttribute("macrotext1"), "/use 0 2", locale .. ": secure macro matches equip command")

        -- While combine is active and not skipped, merchant button holds both swords back
        local heldCands = ns.BagActions.ScanMerchant()
        eq(#heldCands, 0, locale .. ": merchant holds back ZF swords while profitable combine is active")

        -- Entering combat stays completely taint-free
        env.state.combat = true
        local okC, errC = pcall(function()
            env.FireEvent("PLAYER_REGEN_DISABLED")
            ns.HUD.Refresh()
        end)
        eq(okC, true, locale .. ": combine HUD stays taint-free in combat: " .. tostring(errC))
        env.state.combat = false
        env.FireEvent("PLAYER_REGEN_ENABLED")

        -- Step 1 executed: Jang'thraze moves to Main Hand (slot 16) with 30s equip cooldown
        env.state.bags[0].items[2] = nil
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-1-0-jang-hud" }
        env.state.equipCooldowns[16] = { start = env.GetTime(), duration = 30 }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Stage 2: 30s equip cooldown countdown
        local act2 = ns.BagActions.GetHudAction()
        assert(act2 and act2.kind == "combine", locale .. ": HUD stays on combine during 30s cooldown")
        eq(act2.item.stage, "cooldown", locale .. ": stage 2 is cooldown")
        eq(btn.spellIco:GetTexture(), 135350, locale .. ": Sul'thraze icon during cooldown")
        eq(act2.item.cooldownRem, 30, locale .. ": countdown starts at 30s")
        eq(ns.BagActions.HasCombineCooldown(), true, locale .. ": HasCombineCooldown active during 30s wait")
        eq(act2.spec.disabled, true, locale .. ": button disabled during equip cooldown")
        eq(btn:GetAttribute("type1"), nil, locale .. ": secure type1 cleared during cooldown")
        eq(btn:GetAttribute("macrotext1"), nil, locale .. ": secure macrotext1 cleared during cooldown")
        eq(btn.valFs:GetText(), "0:30", locale .. ": HUD button displays 0:30 countdown")

        -- Clicking during cooldown stays quiet without hiding the button
        btn._scripts.PreClick(btn, "LeftButton")
        eq(btn:IsShown(), true, locale .. ": clicking during cooldown does not hide/flicker button")

        -- Tick 12 seconds forward -> live HUD tick refreshes countdown to 0:18
        env.state.now = env.state.now + 12
        ns.HUD.Refresh(true, env.state.now)
        eq(btn.valFs:GetText(), "0:18", locale .. ": 1s HUD tick updates countdown live to 0:18")
        ns.BagActions.ShowCombineTooltip(btn)
        assert(#env.GameTooltip.lines >= 4, locale .. ": combine cooldown tooltip renders cleanly")

        -- Tick past 30s cooldown -> flips automatically to Stage 3: Ready (/use 16)
        env.state.now = env.state.now + 19
        env.FireEvent("BAG_UPDATE_COOLDOWN")
        ns.HUD.Refresh(true, env.state.now)

        local act3 = ns.BagActions.GetHudAction()
        assert(act3 and act3.kind == "combine", locale .. ": HUD transitions to ready combine")
        eq(act3.item.stage, "ready", locale .. ": stage 3 is ready")
        eq(btn.spellIco:GetTexture(), 135350, locale .. ": Sul'thraze icon during ready")
        eq(act3.item.cooldownRem, 0, locale .. ": cooldown reached 0")
        eq(ns.BagActions.HasCombineCooldown(), false, locale .. ": HasCombineCooldown clears when ready")
        eq(act3.spec.disabled, false, locale .. ": stage 3 button enabled")
        eq(act3.spec.macro, "/use 16", locale .. ": stage 3 uses equipped Main Hand slot 16")
        eq(btn:GetAttribute("type1"), "macro", locale .. ": secure button re-armed as macro")
        eq(btn:GetAttribute("macrotext1"), "/use 16", locale .. ": secure macrotext1 is /use 16")
        eq(ns.BagActions.CanCombine(act3.item), true, locale .. ": CanCombine approves stage 3 /use 16")

        -- Step 3 executed -> Call of Sul'thraze finishes -> tracker swaps items, HUD clears combine
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        env.state.bags[0].items[1] = nil
        env.state.equipment[16] = nil
        env.state.bags[0].items[3] = { itemID = 9372, stackCount = 1, hyperlink = sulLink, quality = 4, isBound = true, guid = "Item-1-0-sul-hud" }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.BagActions.GetHudAction(), nil, locale .. ": HUD clears combine action once Sul'thraze is forged")
        eq(ns.Tracker.GetStats().vendorCopper, 63136, locale .. ": session value upgraded to Sul'thraze")
    end
end)

test("HUD combine guards: class/level, off-hand slot 17, Unique Sul'thraze, higher DE value, Skip & town resting", function()
    -- (a) Priest cannot equip swords -> no combine prompt, merchant sells both normally
    do
        local env, ns = boot({ now = 1700720000, locale = "enUS", class = "PRIEST", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-p-1" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-p-2" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.BagActions.ScanCombine(), nil, "Priest is not offered sword combine")
        eq(#ns.BagActions.ScanMerchant(), 2, "Priest can vendor both ZF swords normally")
    end

    -- (b) Level 44 Paladin (below Jang'thraze req level 45) -> no combine prompt
    do
        local env, ns = boot({ now = 1700721000, locale = "enUS", class = "PALADIN", level = 44 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-l-1" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-l-2" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.BagActions.ScanCombine(), nil, "character below level 45 is not offered Jang'thraze equip")
    end

    -- (c) Already carrying Unique Sul'thraze (9372) -> no combine prompt
    do
        local env, ns = boot({ now = 1700722000, locale = "enUS", class = "WARRIOR", level = 60 })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        env.state.bags[0].items[5] = { itemID = 9372, stackCount = 1, hyperlink = sulLink, quality = 4, isBound = true, guid = "Item-u-sul" }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-u-1" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-u-2" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.BagActions.ScanCombine(), nil, "already owning Unique Sul'thraze suppresses combine prompt")
        eq(#ns.BagActions.ScanMerchant(), 2, "swords remain sellable when Unique Sul'thraze is already owned")
    end

    -- (d) Enchanter where DE pays more than Sul'thraze (e.g. 4g DE per blue sword = 8g > 6.31g) -> no combine
    do
        local env, ns = boot({ now = 1700723000, locale = "enUS", class = "MAGE", level = 60, enchanter = true })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.TSM_API = {
            ToItemString = function(link) return link and link:match("item:%d+") end,
            GetCustomPriceValue = function(src, itemStr)
                if src == "Destroy" and (itemStr == "item:9379" or itemStr == "item:11086") then return 45000 end
            end,
        }
        ns.Prices.InvalidateCache()
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-e-1" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-e-2" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        eq(ns.BagActions.ScanCombine(), nil, "combine suppressed when disenchanting both swords pays more than Sul'thraze")
    end

    -- (e) Skip Combine releases both swords to Merchant Sell; Off-Hand slot 17 works when manually equipped in town (resting)
    do
        local env, ns = boot({ now = 1700724000, locale = "deDE", class = "ROGUE", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        ns.db.hud.autoPauseIdle = true
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-r-1" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-r-2" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Resting in Gadgetzan: manually equip Jang'thraze in Off-Hand (slot 17)
        env.state.resting = true
        ns.Tracker.CheckIdleAutoPause()
        eq(ns.db.session.autoPauseReason, "resting", "paused in resting town")
        env.state.bags[0].items[2] = nil
        env.state.equipment[17] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-r-2" }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, true)
        env.FireEvent("BAG_UPDATE_DELAYED")

        local act = ns.BagActions.GetHudAction()
        assert(act and act.kind == "combine", "off-hand equipped Jang'thraze offered in resting town")
        eq(act.item.equipSlot, 17, "detects off-hand slot 17")
        eq(act.spec.macro, "/use 17", "ready macro targets off-hand slot 17")

        -- Skip Combine hides prompt and releases remaining bag sword to merchant
        ns.BagActions.SkipCombine()
        eq(ns.BagActions.GetHudAction(), nil, "SkipCombine hides prompt for this session")
        eq(#ns.BagActions.ScanMerchant(), 1, "SkipCombine releases Sang'thraze in bags for vendor sell")
    end
end)

test("equipped gear protection, swap-back recovery, cross-run & town runHistory amend, holds, DE exclusion, ticker & zone context reset", function()
    -- (a) Pre-existing/enchanted equipped Jang'thraze is never consumed; enchanted Sang'thraze is rejected
    do
        local env, ns = boot({ now = 1700730000, locale = "enUS", class = "WARRIOR", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        local enchJang = "|cff0070dd|Hitem:11086:1900:::::::60:::::::|h[Jang'thraze the Protector]|h|r"
        local enchSang = "|cff0070dd|Hitem:9379:1900:::::::60:::::::|h[Sang'thraze the Deflector]|h|r"
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        -- Player already wears an old enchanted Jang'thraze before the session starts
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = enchJang, quality = 3, isBound = true, guid = "Item-old-worn-jang" }
        ns.Tracker.StartSession()

        -- Loot a fresh session pair into bags
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-new-sang" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-new-jang" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        local act = ns.BagActions.GetHudAction()
        eq(act, nil, "pre-existing worn enchanted Jang'thraze blocks combine so WoW can never consume it")

        -- Once the old worn Jang'thraze is unequipped/removed, the clean session pair becomes combinable
        env.state.equipment[16] = nil
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        env.FireEvent("BAG_UPDATE_DELAYED")
        act = ns.BagActions.GetHudAction()
        assert(act and act.kind == "combine", "offers combine for clean session pair once old worn Jang'thraze is removed")
        eq(act.item.stage, "equip", "targets equip stage for session bag Jang'thraze")
        eq(act.item.guid, "Item-new-jang", "targets only the session-approved bag Jang'thraze")

        -- Enchanting Sang'thraze in bags blocks combine immediately
        env.state.bags[0].items[1].hyperlink = enchSang
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(ns.BagActions.ScanCombine(), nil, "enchanted Sang'thraze in bags is protected from combine")
    end

    -- (b) Swapping Jang'thraze back to bags during 30s cooldown restores approval for both combine and merchant
    do
        local env, ns = boot({ now = 1700731000, locale = "deDE", class = "PALADIN", level = 60 })
        ns.HUD.SetShown(false)
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-sw-sang" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-sw-jang" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Equip session Jang'thraze -> 30s cooldown
        env.state.bags[0].items[2] = nil
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-sw-jang" }
        env.state.equipCooldowns[16] = { start = env.GetTime(), duration = 30 }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(ns.BagActions.HasCombineCooldown(), true, "cooldown active after equipping session Jang'thraze")

        -- Even with HUD hidden, HasCombineCooldown live-expires past 30s so idle ticker sleeps cleanly
        env.state.now = env.state.now + 31
        eq(ns.BagActions.HasCombineCooldown(), false, "HasCombineCooldown expires live even while HUD is hidden")

        -- Swap Jang'thraze back into bags unmodified -> session ownership is restored
        env.state.equipment[16] = nil
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-sw-jang" }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        env.FireEvent("BAG_UPDATE_DELAYED")

        local backAct = ns.BagActions.GetHudAction()
        assert(backAct and backAct.kind == "combine" and backAct.item.stage == "equip", "swapped-back Jang'thraze returns to equip stage")
        ns.BagActions.SkipCombine()
        eq(#ns.BagActions.ScanMerchant(), 2, "swapped-back Jang'thraze remains sellable at merchant after SkipCombine")
    end

    -- (c) Cross-run combine amends Run #1 (no double-counting!) and town combine amends finished runHistory/RunReview
    do
        local env, ns = boot({ now = 1700732000, locale = "enUS", class = "PALADIN", level = 60 })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.state.now = env.state.now + 200
        ns.Tracker.FinishRun(env.state.now)

        local hist1 = ns.db.runHistory[1]
        eq(hist1.copper, 26383, "Run #1 recorded Sang'thraze before combine")

        env.state.now = env.state.now + 20
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))

        eq(hist1.copper, 0, "cross-run combine deducts consumed Sang'thraze from finished Run #1")
        eq(ns.Tracker.GetRunState(env.state.now).copper, 63136, "active Run #2 receives Sul'thraze")
        eq(hist1.copper + ns.Tracker.GetRunState(env.state.now).copper, 63136, "zero double counting across Run #1 + Run #2")
        eq(ns.db.lifetime.zones["inst:209"].measuredCopper, 0, "lifetime measuredCopper for finished Run #1 amended cleanly")
    end

    do
        local env, ns = boot({ now = 1700733000, locale = "deDE", class = "PALADIN", level = 60 })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.state.now = env.state.now + 200
        ns.Tracker.FinishRun(env.state.now)

        -- Combine after leaving ZF -> finished runHistory[1] & lifetime measuredCopper update to Sul'thraze
        env.state.inInstance, env.state.instanceType, env.state.instanceID = false, "none", 0
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        eq(ns.db.runHistory[1].copper, 63136, "post-run combine updates finished runHistory[1] to Sul'thraze")
        eq(ns.db.runHistory[1].confirmed, 63136, "post-run combine updates finished run confirmed gold")
        eq(ns.db.lifetime.zones["inst:209"].measuredCopper, 63136, "post-run combine updates lifetime measuredCopper")
    end

    -- (d) Manual pause hold, cold 9372 waiting hold, surplus copy sellable, DE exclusion & non-farm UI push guard
    do
        local env, ns = boot({ now = 1700734000, locale = "enUS", class = "MAGE", level = 60, enchanter = true })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        -- DE pays 2g 95s per sword (above single vendor 2g 63s/2g 74s, but 2*2g 95s = 5g 90s < 6g 31s Sul'thraze!)
        env.TSM_API = {
            ToItemString = function(link) return link and link:match("item:%d+") end,
            GetCustomPriceValue = function(src, itemStr)
                if src == "Destroy" and (itemStr == "item:9379" or itemStr == "item:11086") then return 31053 end
            end,
        }
        ns.Prices.InvalidateCache()
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-h-s1" }
        env.state.bags[0].items[2] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-h-s2" }
        env.state.bags[0].items[3] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-h-j1" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- DE.Scan holds 1x Sang'thraze + 1x Jang'thraze out of DE queue; only surplus 2nd Sang'thraze enters DE queue
        local deQ = ns.Disenchant.GetQueue()
        eq(#deQ, 1, "DE queue excludes active combine pair and keeps only surplus 2nd Sang'thraze")

        -- Mail open blocks PUSHED Sul'thraze from consuming session swords
        env.FireEvent("MAIL_SHOW")
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_PUSHED_SELF:format(sulLink))
        eq(ns.db.session.items[ns.Tracker.LootKey(sulLink, 9372)], nil, "MAIL_SHOW blocks PUSHED Sul'thraze")
        env.FireEvent("MAIL_CLOSED")

        -- SkipCombine immediately frees the held swords into the DE queue
        ns.BagActions.SkipCombine()
        eq(#ns.Disenchant.GetQueue(), 3, "SkipCombine releases held swords into DE queue")
    end

    -- (d2) Non-enchanter merchant holds: manual pause, cold 9372 waiting hold, and surplus 2nd copy sellable
    do
        local env, ns = boot({ now = 1700734500, locale = "enUS", class = "PALADIN", level = 60, enchanter = false })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-m-s1" }
        env.state.bags[0].items[2] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-m-s2" }
        env.state.bags[0].items[3] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-m-j1" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        ns.Tracker.PauseSession()
        eq(#ns.BagActions.ScanMerchant(), 1, "manual pause still holds 1 combine pair at merchant and sells only surplus 2nd Sang'thraze")

        local savedSul = env.state.items[9372]
        env.state.items[9372] = nil
        ns.Prices.InvalidateCache()
        eq(#ns.BagActions.ScanMerchant(), 1, "cold 9372 cache holds 1 combine pair as waiting at merchant")
        env.state.items[9372] = savedSul
        ns.Prices.InvalidateCache()
    end

    -- (e) Stuck UI context clears on PLAYER_LEAVING_WORLD so fresh loot (e.g. Big-mouth Clam) is approved after zoning
    do
        local env, ns = boot({ now = 1700735000, locale = "enUS", class = "PALADIN", level = 60 })
        local clamLink = "|cnIQ1:|Hitem:7973::::::::60:1486::1::1:28:5255:::::|h[Big-mouth Clam]|h|r"
        env.state.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clamLink, quality = 1, icon = 134433, sellPrice = 46, classID = 15 }
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()

        -- Simulate a stuck MERCHANT_SHOW without MERCHANT_CLOSED before zoning into ZF
        env.FireEvent("MERCHANT_SHOW")
        eq(ns.LootIdentity.Blocked(), true, "MERCHANT_SHOW sets LootIdentity.Blocked")
        env.FireEvent("PLAYER_LEAVING_WORLD")
        env.FireEvent("PLAYER_ENTERING_WORLD")
        eq(ns.LootIdentity.Blocked(), false, "PLAYER_LEAVING_WORLD clears stale UI context")
        for i = #env.state.timers, 1, -1 do
            if env.state.timers[i].delay == 1 then env.state.timers[i].cb(); break end
        end

        env.state.bags[0].items[1] = { itemID = 7973, stackCount = 1, hyperlink = clamLink, hasLoot = true, iconFileID = 134433, guid = "Item-clam-1" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(clamLink))
        env.FireEvent("BAG_UPDATE_DELAYED")
        local act = ns.BagActions.GetHudAction()
        assert(act and act.kind == "open" and act.item.id == 7973, "Big-mouth Clam is approved and offered to open after zoning")
    end
end)

test("multi-copy/worn Sang'thraze, bag-before-equip race, cold link, DE waiting/stale, 1s ticker resting transition, ResetSession pendingVendor & frozen run values", function()
    -- (a) Worn enchanted Sang'thraze OR unapproved 2nd Sang'thraze in bags blocks combine
    do
        local env, ns = boot({ now = 1700740000, locale = "enUS", class = "WARRIOR", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        local enchSang = "|cff0070dd|Hitem:9379:1900:::::::60:::::::|h[Sang'thraze the Deflector]|h|r"
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        env.state.equipment[16] = { itemID = 9379, stackCount = 1, hyperlink = enchSang, quality = 3, isBound = true, guid = "Item-worn-sang" }
        ns.Tracker.StartSession()

        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-sess-sang" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-sess-jang" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(ns.BagActions.ScanCombine(), nil, "worn enchanted Sang'thraze blocks combine")

        -- Move worn enchanted Sang'thraze into bags alongside session Sang'thraze -> still blocked
        env.state.equipment[16] = nil
        env.state.bags[0].items[4] = { itemID = 9379, stackCount = 1, hyperlink = enchSang, quality = 3, isBound = true, guid = "Item-worn-sang" }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(ns.BagActions.ScanCombine(), nil, "unapproved/enchanted 2nd Sang'thraze in bags blocks combine")

        -- Remove old Sang'thraze -> clean session pair becomes combinable
        env.state.bags[0].items[4] = nil
        env.FireEvent("BAG_UPDATE_DELAYED")
        assert(ns.BagActions.ScanCombine() ~= nil, "clean session pair becomes combinable once old Sang'thraze is removed")
    end

    -- (b) BAG_UPDATE_DELAYED arriving BEFORE PLAYER_EQUIPMENT_CHANGED + transient nil GetInventoryItemLink
    do
        local env, ns = boot({ now = 1700741000, locale = "deDE", class = "PALADIN", level = 60 })
        ns.HUD.SetShown(true)
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-race-sang" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-race-jang" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Equip Jang'thraze and fire BAG_UPDATE_DELAYED FIRST (before PLAYER_EQUIPMENT_CHANGED!)
        env.state.bags[0].items[2] = nil
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-race-jang" }
        env.state.equipCooldowns[16] = { start = env.GetTime(), duration = 30 }
        env.FireEvent("BAG_UPDATE_DELAYED")
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

        local act = ns.BagActions.GetHudAction()
        assert(act and act.kind == "combine" and act.item.stage == "cooldown", "BAG_UPDATE_DELAYED before PLAYER_EQUIPMENT_CHANGED preserves combineEquipped")

        -- Simulate cold GetInventoryItemLink returning nil on reload/equipment check -> must NOT wipe combineEquipped
        local origLinkFn = env.GetInventoryItemLink
        env.GetInventoryItemLink = function() return nil end
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        assert(ns.db.session.combineEquipped and ns.db.session.combineEquipped[ns.CharKey()]["Item-race-jang"] ~= nil,
            "transient nil GetInventoryItemLink does not delete combineEquipped")
        env.GetInventoryItemLink = origLinkFn
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")
        assert(ns.BagActions.GetHudAction() and ns.BagActions.GetHudAction().kind == "combine",
            "combine recovers cleanly once GetInventoryItemLink is readable again")
    end

    -- (c) DE.Scan protects combineWaiting on cold 9372 cache, and stale DE price suppresses combine
    do
        local env, ns = boot({ now = 1700742000, locale = "enUS", class = "MAGE", level = 60, enchanter = true })
        local sangLink, jangLink = registerSulthrazeItems(env)
        local deAge = 0
        env.Auctionator = {
            API = {
                v1 = {
                    GetDisenchantPriceByItemID = function(_, id)
                        if id == 9379 or id == 11086 then return 31000 end
                    end,
                    GetAuctionAgeByItemID = function() return deAge end,
                },
            },
        }
        ns.Prices.InvalidateCache()
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-dw-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-dw-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))

        -- Cold 9372 cache: DE.Scan must NOT offer Sang'thraze or Jang'thraze for disenchant
        local savedSul = env.state.items[9372]
        env.state.items[9372] = nil
        ns.Prices.InvalidateCache()
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(#ns.Disenchant.GetQueue(), 0, "DE.Scan holds combine pair out of DE queue while 9372 metadata is cold")

        -- Restore 9372 metadata, make AH scan stale (age = 4 >= staleDays 2) -> suppress combine recommendation
        env.state.items[9372] = savedSul
        deAge = 4
        ns.Prices.InvalidateCache()
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(ns.BagActions.ScanCombine(), nil, "stale DE price suppresses irreversible combine recommendation for enchanters")
    end

    -- (d) 1s ticker transitions resting HUD button from 1s -> ready without lockouts, then stops checking in ready state
    do
        local env, ns = boot({ now = 1700743000, locale = "deDE", class = "PALADIN", level = 60 })
        ns.HUD.SetShown(true)
        ns.db.hud.autoPauseIdle = true
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-tk-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-tk-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Auto-pause in town with 0 lockouts and 0 active runs
        env.state.resting = true
        ns.Tracker.CheckIdleAutoPause()
        eq(ns.db.session.running, false, "resting in town pauses session")
        eq(#ns.db.lockouts, 0, "no active lockouts")

        -- Equip Jang'thraze with 30s cooldown
        env.state.bags[0].items[2] = nil
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-tk-j" }
        env.state.equipCooldowns[16] = { start = env.GetTime(), duration = 30 }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")

        local ticker = env.state.tickers[#env.state.tickers]
        assert(ticker and ticker.cb, "HUD 1s ticker registered")
        local btn = env.HIVEFarmHUDDisenchantBtn
        env.state.now = env.state.now + 29
        ticker.cb()
        eq(btn.valFs:GetText(), "0:01", "resting 1s ticker reaches 0:01")

        -- Next second (no BAG_UPDATE_COOLDOWN fired): ticker MUST flip button from 1s disabled -> ready /use 16
        env.state.now = env.state.now + 2
        ticker.cb()
        eq(btn:GetAttribute("type1"), "macro", "resting 1s ticker flips button to ready without BAG_UPDATE_COOLDOWN")
        eq(btn:GetAttribute("macrotext1"), "/use 16", "resting 1s ticker arms /use 16")
        eq(ns.BagActions.HasCombineCooldown(), false, "HasCombineCooldown returns false once ready")
    end

    -- (e) ResetSession (New) persists uncombined BoP swords into pendingVendor; frozen combineValues survive DE price change
    do
        local env, ns = boot({ now = 1700744000, locale = "enUS", class = "PALADIN", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-pv-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-pv-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Clicking New without combining must keep both BoP swords queued in pendingVendor
        ns.Tracker.ResetSession(false)
        local kept = 0
        for _ in pairs(ns.db.pendingVendor[ns.CharKey()]) do kept = kept + 1 end
        eq(kept, 2, "ResetSession persists uncombined ZF swords to pendingVendor")
        eq(#ns.BagActions.ScanMerchant(), 0, "but never sells the pair below the value of the finished sword")
    end

    do
        local env, ns = boot({ now = 1700745000, locale = "enUS", class = "MAGE", level = 60, enchanter = true })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        ns.db.prices.bopUseDisenchant = true
        ns.db.prices.deductAHCut = false
        local deVal = 29500
        env.TSM_API = {
            ToItemString = function(link) return link and link:match("item:%d+") end,
            GetCustomPriceValue = function(src, itemStr)
                if src == "Destroy" and itemStr == "item:9379" then return deVal end
            end,
        }
        ns.Prices.InvalidateCache()
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.state.now = env.state.now + 200
        ns.Tracker.FinishRun(env.state.now)
        local hist1 = ns.db.runHistory[1]
        eq(hist1.copper, 29500, "Run #1 froze Sang'thraze at 2g 95s DE value")

        -- DE price shifts down to vendor before combining in Run #2 -> Run #1 still reconciles to exact 0c
        deVal = 20000
        ns.Prices.InvalidateCache()
        ns.Tracker.RevalueAllItems()
        env.state.now = env.state.now + 20
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        eq(hist1.copper, 0, "frozen combineValues deducts exact 29500 from Run #1 despite later DE price change")
        eq(ns.db.lifetime.zones["inst:209"].measuredCopper, 0, "lifetime measuredCopper leaves zero drift after price shift")
    end
end)

test("low-bag junk vs equipped combine, GCD cooldown zero-scan, partial DE, merchant cold-load, swap-back gap & deferred combineValues", function()
    -- (a) Low free bag slots (<= 2) with gray junk: Drop Junk precedes equip stage, but equipped cooldown/ready stays visible
    do
        local env, ns = boot({ now = 1700750000, locale = "deDE", class = "PALADIN", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        local grayLink = "|cff9d9d9d|Hitem:1520::::::::60:::::::|h[Troll Sweat]|h|r"
        env.state.items[1520] = { id = 1520, name = "Troll Sweat", link = grayLink, quality = 0, icon = 132788, sellPrice = 71, classID = 15, subClassID = 0, bindType = 0 }
        -- 4-slot bag with 3 items -> 1 free slot (<= 2 triggers low-bag Drop Junk)
        env.state.bags[0] = { slots = 4, bagType = 0, items = {
            [1] = { itemID = 1520, stackCount = 1, hyperlink = grayLink, quality = 0, guid = "Item-gray-1" },
        } }
        ns.Tracker.StartSession()
        env.state.bags[0].items[2] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-lb-s" }
        env.state.bags[0].items[3] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-lb-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Before equipping (equip stage): Drop Junk still takes priority at <= 2 free slots
        eq(ns.BagActions.GetHudAction().kind, "junk", "Drop Junk still precedes unequipped combine stage at <= 2 free slots")

        -- After equipping Jang'thraze (putting old 2H into slot 3 -> still 1 free slot!): 30s cooldown & ready MUST stay visible
        local oldWep = "|cffa335ee|Hitem:19323::::::::60:::::::|h[The Unstoppable Force]|h|r"
        env.state.items[19323] = { id = 19323, name = "The Unstoppable Force", link = oldWep, quality = 4, icon = 133045, sellPrice = 50000, classID = 2, subClassID = 5, bindType = 1 }
        env.state.bags[0].items[3] = { itemID = 19323, stackCount = 1, hyperlink = oldWep, quality = 4, isBound = true, guid = "Item-old-2h" }
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-lb-j" }
        env.state.equipCooldowns[16] = { start = env.GetTime(), duration = 30 }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")

        local actCD = ns.BagActions.GetHudAction()
        assert(actCD and actCD.kind == "combine" and actCD.item.stage == "cooldown", "30s combine countdown stays visible ahead of Drop Junk at <= 2 free slots")

        env.state.now = env.state.now + 31
        local actReady = ns.BagActions.GetHudAction()
        assert(actReady and actReady.kind == "combine" and actReady.item.stage == "ready", "ready combine stays visible ahead of Drop Junk at <= 2 free slots")
    end

    -- (b) BAG_UPDATE_COOLDOWN in equip stage or combat triggers zero bag slot scans
    do
        local env, ns = boot({ now = 1700751000, locale = "enUS", class = "PALADIN", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-cd-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-cd-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        local bagReads = 0
        local origInfo = env.C_Container.GetContainerItemInfo
        env.C_Container.GetContainerItemInfo = function(b, s)
            bagReads = bagReads + 1
            return origInfo(b, s)
        end
        env.FireEvent("BAG_UPDATE_COOLDOWN")
        eq(bagReads, 0, "BAG_UPDATE_COOLDOWN in equip stage performs zero bag scans")

        env.state.bags[0].items[2] = nil
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-cd-j" }
        env.state.equipCooldowns[16] = { start = env.GetTime(), duration = 30 }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")
        bagReads = 0
        env.state.combat = true
        env.FireEvent("BAG_UPDATE_COOLDOWN")
        eq(bagReads, 0, "BAG_UPDATE_COOLDOWN in combat performs zero bag scans")
        env.state.combat = false
        env.FireEvent("BAG_UPDATE_COOLDOWN")
        eq(bagReads, 0, "BAG_UPDATE_COOLDOWN out of combat checks only equip cooldown with zero bag scans")
    end

    -- (c) Partial DE quote (deStatus == "partial") suppresses combine for Enchanters
    do
        local env, ns = boot({ now = 1700752000, locale = "enUS", class = "MAGE", level = 60, enchanter = true })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.GoldwrightAPI = {
            version = 3,
            IsReady = function() return true end,
            GetPrice = function(_, kind)
                if kind == "disenchant" then return 28000 end
            end,
            GetPriceInfo = function()
                -- Missing normal/market/min -> partial material status
                return { time = env.state.now }
            end,
        }
        ns.Prices.InvalidateCache()
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-pt-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-pt-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")
        eq(ns.BagActions.ScanCombine(), nil, "partial DE status suppresses irreversible combine recommendation")
    end

    -- (d) Cold 9372 resolving while merchant is open refreshes combineCand immediately for merchant close
    do
        local env, ns = boot({ now = 1700753000, locale = "enUS", class = "PALADIN", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-mc-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-mc-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        local savedSul = env.state.items[9372]
        env.state.items[9372] = nil
        ns.Prices.InvalidateCache()
        env.FireEvent("BAG_UPDATE_DELAYED")

        env.FireEvent("MERCHANT_SHOW")
        eq(#ns.BagActions.ScanMerchant(), 0, "cold 9372 holds swords at merchant")
        env.state.items[9372] = savedSul
        ns.Prices.InvalidateCache()
        env.FireEvent("ITEM_DATA_LOAD_RESULT", 9372, true)
        -- Drain queued 0s refresh timer while merchant is still open
        for i = #env.state.timers, 1, -1 do
            if env.state.timers[i].delay == 0 then env.state.timers[i].cb(); break end
        end
        env.FireEvent("MERCHANT_CLOSED")
        local act = ns.BagActions.GetHudAction()
        assert(act and act.kind == "combine", "combineCand is already populated right after MERCHANT_CLOSED without another bag event")
    end

    -- (e) Swapping Jang'thraze back to bags across a transient bag gap preserves combineEquipped until readable
    do
        local env, ns = boot({ now = 1700754000, locale = "enUS", class = "PALADIN", level = 60 })
        local sangLink, jangLink = registerSulthrazeItems(env)
        env.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        ns.Tracker.StartSession()
        env.state.bags[0].items[1] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, quality = 3, isBound = true, guid = "Item-gp-s" }
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-gp-j" }
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Equip Jang'thraze
        env.state.bags[0].items[2] = nil
        env.state.equipment[16] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, quality = 3, isBound = true, guid = "Item-gp-j" }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
        env.FireEvent("BAG_UPDATE_DELAYED")

        -- Swap back to bags with transient missing hyperlink (bag gap/deferred)
        env.state.equipment[16] = nil
        env.state.bags[0].items[2] = { itemID = 11086, stackCount = 1, hyperlink = nil, quality = 3, isBound = true, guid = "Item-gp-j" }
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        env.FireEvent("BAG_UPDATE_DELAYED")
        assert(ns.db.session.combineEquipped[ns.CharKey()]["Item-gp-j"] ~= nil, "bag gap during swap-back does not wipe combineEquipped")

        -- Hyperlink finishes loading -> approved[guid] is restored seamlessly
        env.state.bags[0].items[2].hyperlink = jangLink
        env.FireEvent("BAG_UPDATE_DELAYED")
        local act = ns.BagActions.GetHudAction()
        assert(act and act.kind == "combine" and act.item.stage == "equip", "swap-back recovers approved[guid] cleanly after bag gap clears")
    end

    -- (f) Deferred cold Sang'thraze resolved after FinishRun populates combineValues for exact later combine deduction
    do
        local env, ns = boot({ now = 1700755000, locale = "enUS", class = "PALADIN", level = 60 })
        local sangLink, jangLink, sulLink = registerSulthrazeItems(env)
        local savedSang = env.state.items[9379]
        env.state.items[9379] = nil
        env.state.inInstance, env.state.instanceType, env.state.instanceID, env.state.instanceName = true, "party", 209, "Zul'Farrak"
        ns.Tracker.StartSession()
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(sangLink))
        env.state.now = env.state.now + 200
        ns.Tracker.FinishRun(env.state.now)

        -- Now Sang'thraze metadata loads after FinishRun -> resolves into runHistory[1] AND combineValues
        env.state.items[9379] = savedSang
        env.FireEvent("ITEM_DATA_LOAD_RESULT", 9379, true)
        local hist1 = ns.db.runHistory[1]
        eq(hist1.copper, 26383, "deferred Sang'thraze resolves into finished Run #1")
        assert(hist1.combineValues and hist1.combineValues["item:9379:0"] ~= nil, "resolveDeferred records combineValues on finished run")

        -- Combine in Run #2 -> Run #1 reconciles cleanly to 0c
        env.state.now = env.state.now + 20
        ns.Tracker.StartRun(209, "Zul'Farrak", env.state.now)
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(jangLink))
        env.FireEvent("CHAT_MSG_LOOT", env.LOOT_ITEM_CREATED_SELF:format(sulLink))
        eq(hist1.copper, 0, "deferred combineValues deducts cleanly from Run #1 on later combine")
    end
end)

-- ===========================================================================
-- 55. AHDB (AuctionDB Forever v2.x & legacy) + TSM AHDBMinBuyout support
-- ===========================================================================
test("AHDB direct pricing (Forever v2.x, suffixes, DE, live refresh, legacy) & TSM AHDBMinBuyout", function()
    local NOW = 1794000000

    local function makeForeverAHDB(recordsByHouse, playerHouse)
        local listeners = {}
        local adb = {
            sv = { houses = {} },
            suffixes = true,
            PlayerHouse = function() return playerHouse or "Alliance" end,
            SavedHouse = function(self, house) return self.sv and self.sv.houses and self.sv.houses[house] end,
            SuffixKey = function(self, link)
                if not self.suffixes or not link then return nil end
                local s = link:match("item:([^|]+)")
                if not s then return nil end
                local f = {}
                for v in (s .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
                local bonus = {}
                for i = 14, 13 + (tonumber(f[13]) or 0) do
                    if f[i] ~= "3524" then bonus[#bonus + 1] = f[i] end
                end
                if #bonus == 0 then return nil end
                return f[1] .. ":" .. table.concat(bonus, ":")
            end,
            LastPrice = function(_, key, house)
                local h = recordsByHouse[house]
                return h and h[key] or nil
            end,
            Listen = function(_, name, fn)
                listeners[name] = listeners[name] or {}
                listeners[name][#listeners[name] + 1] = fn
            end,
            Fire = function(self, name, ...)
                for _, fn in ipairs(listeners[name] or {}) do fn(self, ...) end
            end,
        }
        return adb, listeners
    end

    -- (a) Forever v2.x loading guard, house routing, min buyout, bid-only skip, staleness & live refresh
    do
        local env, ns = boot({ now = NOW, locale = "enUS" })
        local clothLink = "|cffffffff|Hitem:14047::::::::60:::::::|h[Runecloth]|h|r"
        local gearLink = "|cff1eff00|Hitem:15100::::::::60:::::::|h[Plain Green Helm]|h|r"
        local rareLink = "|cff0070dd|Hitem:15101::::::::60:::::::|h[Rare Blade]|h|r"
        env.state.items[14047] = {
            id = 14047, name = "Runecloth", link = clothLink,
            quality = 1, sellPrice = 400, classID = 7, subClassID = 5, bindType = 0,
        }
        env.state.items[15100] = {
            id = 15100, name = "Plain Green Helm", link = gearLink,
            quality = 2, itemLevel = 58, sellPrice = 5000, classID = 4, subClassID = 1, bindType = 2,
        }
        env.state.items[15101] = {
            id = 15101, name = "Rare Blade", link = rareLink,
            quality = 3, itemLevel = 58, sellPrice = 10000, classID = 2, subClassID = 7, bindType = 2,
        }
        env.state.items[14344] = {
            id = 14344, name = "Large Brilliant Shard", link = "|cff0070dd|Hitem:14344::::::::60:::::::|h[Large Brilliant Shard]|h|r",
            quality = 3, sellPrice = 0, classID = 7, subClassID = 12, bindType = 0,
        }
        env.state.items[20725] = {
            id = 20725, name = "Nexus Crystal", link = "|cffa335ee|Hitem:20725::::::::60:::::::|h[Nexus Crystal]|h|r",
            quality = 4, sellPrice = 0, classID = 7, subClassID = 12, bindType = 0,
        }
        env.state.items[12662] = {
            id = 12662, name = "Demonic Rune", link = "|cff1eff00|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r",
            quality = 2, sellPrice = 0, classID = 0, subClassID = 0, bindType = 1,
        }
        env.state.items[20520] = {
            id = 20520, name = "Dark Rune", link = "|cff1eff00|Hitem:20520::::::::60:::::::|h[Dark Rune]|h|r",
            quality = 2, sellPrice = 0, classID = 0, subClassID = 0, bindType = 0,
        }

        -- Loading guard: AuctionDB present with LastPrice + SavedHouse, but sv not yet loaded
        local records = {
            Alliance = {
                [14047] = { NOW - 300, 2000, 2500, 40 },
                [15100] = { NOW - 3 * 86400, 40000, 42000, 2 }, -- stale (>= 2 days)
                [14344] = { NOW - 600, 50000, 52000, 12 },
                [20725] = { NOW - 600, 100000, 105000, 5 },
                [20520] = { NOW - 600, 90000, 95000, 8 },
            },
            Horde = {
                [14047] = { NOW - 60, 999999, 999999, 1 },
            },
        }
        local adb = makeForeverAHDB(records, "Alliance")
        adb.sv = nil
        env.AuctionDB = adb
        eq(ns.Prices.IsAvailable("ahdb"), false, "AHDB reports unavailable before sv.houses is initialized")
        eq(ns.Prices.IsInstalled("ahdb"), true)
        eq(ns.Prices.IsInstalled("tsm"), false, "an addon that isn't there does not")
        local deLoadVal, _, deLoadStatus = ns.Prices.GetDisenchantValue(rareLink, 15101)
        eq(deLoadVal, nil, "loading AHDB has no DE estimate yet")
        eq(deLoadStatus, "missing", "loading AHDB keeps missing status rather than vendor-only")

        -- Finish loading AuctionDB -> OnAddonLoaded registers listeners & makes AHDB available
        adb.sv = { houses = { Alliance = {} } }
        env.FireEvent("ADDON_LOADED", "AuctionDB")
        eq(ns.Prices.IsAvailable("ahdb"), true, "AHDB becomes available once sv.houses is ready")

        -- Fresh Alliance price wins (Horde price ignored)
        local vCloth, srcCloth, isAHCloth, staleCloth = ns.Prices.Evaluate(clothLink, 14047)
        eq(vCloth, 1900, "AHDB quotes Alliance min buyout (20s - 5% cut = 19s)")
        eq(srcCloth, "AHDB", "source tag is AHDB")
        eq(isAHCloth, true, "AHDB quote marked as AH")
        eq(staleCloth, false, "fresh AHDB scan not marked stale")

        -- Bid-only entry (min == 0) is ignored -> falls back to vendor
        records.Alliance[14047] = { NOW - 60, 0, 0, 3 }
        ns.Prices.InvalidateCache()
        local vBidOnly, srcBidOnly = ns.Prices.Evaluate(clothLink, 14047)
        eq(vBidOnly, 400, "AHDB bid-only listing (min == 0) falls back to vendor")
        eq(srcBidOnly, "VND", "bid-only listing uses VND")

        -- Stale green gear: GPH estimate protects slow/stale BoE (vendor), saleValue keeps net AH
        local qStale = ns.Prices.GetQuote(gearLink, 15100, true, nil, false)
        eq(qStale.stale, true, "3-day-old AHDB quote flagged stale")
        eq(qStale.value, 5000, "stale green BoE protects GPH estimate at vendor")
        eq(qStale.saleValue, 38000, "stale green BoE retains full net AH saleValue for safety")

        -- Forever DE material fallback via AHDB -> AHDB-DE (ilvl 58 rare = 1x Large Brilliant Shard @ 5g - 5% = 4g 75s)
        local deVal, deSrc, deStatus = ns.Prices.GetDisenchantValue(rareLink, 15101)
        eq(deVal, 47500, "AHDB material prices power Forever DE fallback")
        eq(deSrc, "AHDB-DE", "AHDB DE fallback tagged AHDB-DE")
        eq(deStatus, nil, "fresh AHDB material estimate has no warning status")

        -- Demonic Rune as Dark Rune proxy via AHDB (full buy price, no 5% cut)
        ns.db.prices.demonicRuneAsDarkRune = true
        local qRune = ns.Prices.GetQuote(env.state.items[12662].link, 12662, true)
        eq(qRune.value, 90000, "Demonic Rune proxy uses full AHDB Dark Rune buyout (no 5% cut)")
        eq(qRune.source, "AHDB", "Demonic Rune proxy source is AHDB")
        ns.db.prices.demonicRuneAsDarkRune = false

        -- Live refresh callbacks (debounced across SCAN_DATA + SCAN_LINKS + SCAN_TOTALS and HISTORY_MERGED)
        local updates = 0
        ns.On("PRICES_UPDATED", function() updates = updates + 1 end)
        local timersBefore = #env.state.timers
        records.Alliance[14047] = { NOW - 10, 3000, 3200, 15 }
        adb:Fire("SCAN_DATA")
        adb:Fire("SCAN_LINKS")
        adb:Fire("SCAN_TOTALS")
        eq(#env.state.timers, timersBefore + 1, "rapid AHDB scan events debounce to a single C_Timer.After")
        eq(updates, 0, "AHDB scan events are debounced via C_Timer.After")
        env.state.timers[#env.state.timers].cb()
        eq(updates, 1, "coalesced AHDB scan events emit one PRICES_UPDATED")
        local vUpdated, srcUpdated = ns.Prices.Evaluate(clothLink, 14047)
        eq(vUpdated, 2850, "cache invalidated after AHDB scan refresh (30s - 5% = 28s 50c)")
        eq(srcUpdated, "AHDB", "updated price still tagged AHDB")

        local timersBeforeMerge = #env.state.timers
        records.Alliance[14047] = { NOW - 5, 4000, 4200, 20 }
        adb:Fire("HISTORY_MERGED", 14047, "Alliance")
        eq(#env.state.timers, timersBeforeMerge + 1, "HISTORY_MERGED schedules a debounced timer")
        env.state.timers[#env.state.timers].cb()
        eq(updates, 2, "HISTORY_MERGED triggers debounced PRICES_UPDATED")
        local vMerged = ns.Prices.Evaluate(clothLink, 14047)
        eq(vMerged, 3800, "HISTORY_MERGED picks up shared/live AHDB price")

        -- Session loot tooltip maps AHDB -> AuctionDB (AHDB)
        ns.Tracker.StartSession()
        env.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. clothLink .. ".")
        ns.Window.Show("session")
        local sessPage
        for i = 1, #env.state.frames do
            if env.state.frames[i].slotRows and env.state.frames[i].lootRows then sessPage = env.state.frames[i]; break end
        end
        assert(sessPage and sessPage.lootRows[1], "session loot row rendered for AHDB drop")
        sessPage.lootRows[1]:ShowLootTip()
        local tipTxt = table.concat(env.GameTooltip.lines, "\n")
        assert(tipTxt:find(ns.L.SRC_AHDB, 1, true), "session loot tooltip displays full AuctionDB (AHDB) label")
    end

    -- (b) Forever v2.x exact random-suffix handling (SuffixKey + queryVariant safety)
    do
        local env, ns = boot({ now = NOW, locale = "enUS" })
        local monkeyLink = "|cff1eff00|Hitem:6604::::::::60::::1:12721:::|h[Chieftain's Boots of the Monkey]|h|r"
        local whaleLink = "|cff1eff00|Hitem:6604::::::::60::::1:12722:::|h[Chieftain's Boots of the Whale]|h|r"
        env.state.items[6604] = {
            id = 6604, name = "Chieftain's Boots", link = monkeyLink,
            quality = 2, itemLevel = 35, sellPrice = 4000, classID = 4, subClassID = 2, bindType = 2,
        }
        local records = {
            Alliance = {
                [6604] = { NOW - 120, 8000, 9000, 10 },
                ["6604:12721"] = { NOW - 120, 60000, 65000, 3 },
            },
        }
        env.AuctionDB = makeForeverAHDB(records, "Alliance")
        ns.Prices.InvalidateCache()

        -- Exact suffix match: hasQuote = true, missingAuction nil, uses suffix price (6g - 5% = 5g 70s)
        local qMonkey = ns.Prices.GetQuote(monkeyLink, 6604, true, nil, false)
        eq(qMonkey.value, 57000, "exact AHDB random-suffix price used for Monkey variant")
        eq(qMonkey.source, "AHDB", "exact suffix source is AHDB")
        eq(qMonkey.hasQuote, true, "exact AHDB suffix sets hasQuote = true")
        eq(qMonkey.missingAuction, nil, "exact AHDB suffix has no missingAuction flag")

        -- Missing suffix: base itemID supplies GPH estimate, but missingAuction = true protects vendor/DE
        local qWhale = ns.Prices.GetQuote(whaleLink, 6604, true, nil, false)
        eq(qWhale.value, 7600, "unseen suffix falls back to base itemID for GPH estimate (80s - 5%)")
        eq(qWhale.missingAuction, true, "unseen suffix marks missingAuction so auto-vendor stays protected")
        eq(qWhale.hasQuote, false, "unseen suffix never claims exact quote")

        -- Malformed SuffixKey (wrong itemID or bare ID) is rejected by queryVariant
        env.AuctionDB.SuffixKey = function() return "9999:12721" end
        local qBadKey = ns.Prices.GetQuote(monkeyLink, 6604, true, nil, false)
        eq(qBadKey.missingAuction, true, "mismatched AHDB SuffixKey rejected for exact variant")
    end

    -- (c) Legacy MoLib fallback (AHGetAuctionInfoByLink) & pcall safety on throwing AHDB
    do
        local env, ns = boot({ now = NOW, locale = "enUS" })
        local itemLink = "|cff1eff00|Hitem:22445::::::::60:::::::|h[Legacy Drop]|h|r"
        local suffixLink = "|cff1eff00|Hitem:22446::::::::60::::1:12721:::|h[Legacy Drop of the Monkey]|h|r"
        env.state.items[22445] = {
            id = 22445, name = "Legacy Drop", link = itemLink,
            quality = 2, sellPrice = 1000, classID = 7, subClassID = 1, bindType = 0,
        }
        env.state.items[22446] = {
            id = 22446, name = "Legacy Drop", link = suffixLink,
            quality = 2, sellPrice = 1000, classID = 4, subClassID = 1, bindType = 2,
        }
        env.AuctionDB = {
            AHGetAuctionInfoByLink = function(_, link)
                if link == itemLink then
                    return { found = true, minBuyout = 20000.4, ts = NOW - 100 }
                elseif link == suffixLink then
                    return { found = true, minBuyout = 30000, ts = NOW - 100 }
                end
                return { found = false }
            end,
        }
        eq(ns.Prices.IsAvailable("ahdb"), true, "legacy AHDB with AHGetAuctionInfoByLink is available")
        local vLeg, srcLeg, _, staleLeg = ns.Prices.Evaluate(itemLink, 22445, true)
        eq(vLeg, 19000, "legacy AHGetAuctionInfoByLink returns rounded minBuyout (-5% cut)")
        eq(srcLeg, "AHDB", "legacy AHDB tagged AHDB")
        eq(staleLeg, false, "recent legacy AHDB timestamp is fresh")

        -- Legacy AHDB must NOT satisfy exact variant (queryVariant) for random-suffix gear
        local qLegVar = ns.Prices.GetQuote(suffixLink, 22446, true, nil, false)
        eq(qLegVar.missingAuction, true, "legacy AHDB never clears exact suffix variant protection")

        -- Throwing AHDB API degrades safely to vendor
        env.AuctionDB = {
            LastPrice = function() error("corrupt ahdb") end,
            PlayerHouse = function() error("no house") end,
        }
        local vErr, srcErr = ns.Prices.Evaluate(itemLink, 22445, true)
        eq(vErr, 1000, "throwing AHDB safely falls back to vendor")
        eq(srcErr, "VND", "throwing AHDB returns VND")
    end

    -- (d) TSM AHDBMinBuyout: valid TSM source, unregistered fallthrough to direct AHDB, UI picker, hint & tooltips
    do
        for _, loc in ipairs({ "enUS", "deDE" }) do
            local env, ns = boot({ now = NOW, locale = loc })
            local itemLink = "|cff0070dd|Hitem:252899::::::::60:::::::|h[Arcanite Recipe]|h|r"
            env.state.items[252899] = {
                id = 252899, name = "Arcanite Recipe", link = itemLink,
                quality = 3, sellPrice = 5000, classID = 9, subClassID = 1, bindType = 0,
            }
            local ahdbRegisteredInTSM = true
            local ahdbTSMPrice = 80000
            env.TSM_API = {
                ToItemString = function() return "i:252899" end,
                IsCustomPriceValid = function(src)
                    if src == "AHDBMinBuyout" then return ahdbRegisteredInTSM end
                    return src == "DBMinBuyout" or src == "DBMarket" or src == "DBRegionSaleAvg"
                end,
                GetCustomPriceValue = function(src)
                    if src == "AHDBMinBuyout" and ahdbRegisteredInTSM then return ahdbTSMPrice end
                    if src == "DBMinBuyout" then return 500000 end
                    if src == "DBMarket" then return 450000 end
                    if src == "DBRegionSaleRate" then return 12 end
                    return nil
                end,
            }
            local records = {
                Alliance = {
                    [252899] = { NOW - 100, 120000, 130000, 4 },
                },
            }
            env.AuctionDB = makeForeverAHDB(records, "Alliance")
            ns.Prices.InvalidateCache()
            ns.Window.Show("prices")

            local pricesPage
            for i = 1, #env.state.frames do
                if env.state.frames[i].srcRows and env.state.frames[i].tsmSeg then
                    pricesPage = env.state.frames[i]
                    break
                end
            end
            assert(pricesPage and #pricesPage.tsmSeg.buttons == 3, loc .. ": tsmSeg exposes 3 TSM price options")

            -- Legacy/saved AHDBMinBuyout stays respected until the user picks one of the 3 options
            ns.db.prices.tsmSource = "AHDBMinBuyout"
            ns.Prices.InvalidateCache()
            pricesPage:Refresh()
            eq(pricesPage.tsmHint:IsShown(), false, loc .. ": tsmHint stays hidden when AHDBMinBuyout is valid in TSM")

            local vValid, srcValid, _, _, srValid = ns.Prices.Evaluate(itemLink, 252899, true)
            eq(vValid, 76000, loc .. ": valid TSM AHDBMinBuyout returns 8g - 5% = 7g 60s")
            eq(srcValid, "TSM", loc .. ": valid TSM AHDBMinBuyout tagged TSM")
            eq(srValid, 0.12, loc .. ": valid TSM AHDBMinBuyout preserves DBRegionSaleRate")

            -- If AHDBMinBuyout returns nil for an item, TSM must NOT silently fall back to DBMarket; cascade hits direct AHDB
            ahdbTSMPrice = nil
            local vNil, srcNil = ns.Prices.Evaluate(itemLink, 252899, true)
            eq(vNil, 114000, loc .. ": nil TSM AHDBMinBuyout falls through cascade to direct AHDB (12g - 5%)")
            eq(srcNil, "AHDB", loc .. ": cascade resolves nil TSM AHDBMinBuyout via direct AHDB")

            -- If AHDBMinBuyout is NOT registered in TSM (e.g. Forever AHDB v2.x without MoLib bridge):
            -- queryTSM returns nil instead of silently substituting DBMinBuyout/DBMarket, cascade uses direct AHDB,
            -- and Prices tab shows clear unavailable hint.
            ahdbRegisteredInTSM = false
            ns.Prices.InvalidateCache()
            pricesPage:Refresh()
            eq(pricesPage.tsmHint:IsShown(), true, loc .. ": tsmHint visible when AHDBMinBuyout is not registered in TSM")
            eq(pricesPage.tsmHint:GetText(), ns.L.TSM_SOURCE_UNAVAILABLE, loc .. ": tsmHint shows localized unavailable text")

            local vUnreg, srcUnreg = ns.Prices.Evaluate(itemLink, 252899, true)
            eq(vUnreg, 114000, loc .. ": unregistered TSM AHDBMinBuyout never substitutes DBMinBuyout/DBMarket")
            eq(srcUnreg, "AHDB", loc .. ": unregistered TSM AHDBMinBuyout falls cleanly through to direct AHDB")

            -- Hover 3rd button tooltip shows exact string "DBRegionSaleAvg"
            pricesPage.tsmSeg.buttons[3]._scripts.OnEnter(pricesPage.tsmSeg.buttons[3])
            local btnTip = table.concat(env.GameTooltip.lines, "\n")
            assert(btnTip:find("DBRegionSaleAvg", 1, true), loc .. ": 3rd TSM button tooltip shows DBRegionSaleAvg")

            -- Switching back to MinBuyout clears the unavailable hint immediately
            pricesPage.tsmSeg.buttons[1]:Click()
            eq(ns.db.prices.tsmSource, "DBMinBuyout", loc .. ": clicking 1st TSM option restores DBMinBuyout")
            eq(pricesPage.tsmHint:IsShown(), false, loc .. ": tsmHint hides once valid DBMinBuyout is selected")
        end
    end
end)

dofile("tests/modern.lua")(test, eq, boot, stub, addonDir)
dofile("tests/rares.lua")(test, eq, boot, addonDir)
dofile("tests/combine.lua")(test, eq, boot, registerSulthrazeItems)
dofile("tests/bag_safety.lua")(test, eq, boot)
dofile("tests/receipts.lua")(test, eq, boot)
dofile("tests/run_values.lua")(test, eq, boot)
dofile("tests/mine.lua")(test, eq, boot)
dofile("tests/mine_history.lua")(test, eq, boot)
dofile("tests/route_values.lua")(test, eq, boot)
dofile("tests/routes.lua")(test, eq, boot)
dofile("tests/transitions.lua")(test, eq, boot)
dofile("tests/presentation.lua")(test, eq, boot)
dofile("tests/item_rules.lua")(test, eq, boot)
dofile("tests/instances.lua")(test, eq, boot)
dofile("tests/sessions.lua")(test, eq, boot)
dofile("tests/actions.lua")(test, eq, boot, registerSulthrazeItems)
dofile("tests/perf_regressions.lua")(test, eq, boot)
dofile("tests/costs.lua")(test, eq, boot)
dofile("tests/korean.lua")(test, eq, boot)
dofile("tests/loot_list.lua")(test, eq, boot)
dofile("tests/databar.lua")(test, eq, boot)
dofile("tests/late_reset.lua")(test, eq, boot)

if failed > 0 then
    io.stderr:write(("\n%d passed, %d FAILED\n"):format(passed, failed))
    os.exit(1)
end
print(("HIVEFarm tests ok: %d/%d passed"):format(passed, passed))
