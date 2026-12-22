return function(test, eq, boot)
    local function find(e, key)
        for _, frame in ipairs(e.state.frames) do
            if frame[key] then return frame end
        end
    end

    test("ParseMoney and FormatInputMoney handle g/s/c, decimals, commas, zero and reject junk", function()
        local _, n = boot({ locale = "deDE" })
        local P = n.Prices
        eq(P.ParseMoney("0"), 0)
        eq(P.ParseMoney("0g"), 0)
        eq(P.ParseMoney("0g 0s 0c"), 0)
        eq(P.ParseMoney("5"), 50000)
        eq(P.ParseMoney("1.5"), 15000)
        eq(P.ParseMoney("1,5"), 15000)
        eq(P.ParseMoney("0.25"), 2500)
        eq(P.ParseMoney("2g 50s"), 25000)
        eq(P.ParseMoney("2g50s"), 25000)
        eq(P.ParseMoney("1g 25s 50c"), 12550)
        eq(P.ParseMoney("1g 25s 50k"), 12550)
        eq(P.ParseMoney("1k"), 10000000)
        eq(P.ParseMoney("1.5k"), 15000000)
        eq(P.ParseMoney("1,5k"), 15000000)
        eq(P.ParseMoney("0k"), 0)
        eq(P.ParseMoney("50s"), 5000)
        eq(P.ParseMoney("75c"), 75)
        eq(P.ParseMoney("2,5g"), 25000)
        eq(P.ParseMoney("  1.25g  "), 12500)
        eq(P.ParseMoney("1.5c"), nil)
        eq(P.ParseMoney("1g 1.5k"), nil)
        eq(P.ParseMoney("1k 50s"), nil)
        eq(P.ParseMoney("1000k"), nil)
        eq(P.ParseMoney(""), nil)
        eq(P.ParseMoney("   "), nil)
        eq(P.ParseMoney("-5"), nil)
        eq(P.ParseMoney("-1g"), nil)
        eq(P.ParseMoney("abc"), nil)
        eq(P.ParseMoney("1g 2g"), nil)
        eq(P.ParseMoney("1g 50"), nil)
        eq(P.ParseMoney("1.2.3"), nil)
        eq(P.ParseMoney("1000000g"), nil)

        eq(P.FormatInputMoney(0), "0")
        eq(P.FormatInputMoney(50000), "5g")
        eq(P.FormatInputMoney(25000), "2g 50s")
        eq(P.FormatInputMoney(5000), "50s")
        eq(P.FormatInputMoney(75), "75c")
        eq(P.FormatInputMoney(12550), "1g 25s 50c")
    end)

    test("Right-click item popover sets custom 0g for clams, custom prices, market and vendor rules safely", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local L = n.L
            local clamLink = "|cffffffff|Hitem:7973::::::::60:::::::|h[Big-mouth Clam]|h|r"
            local clothLink = "|cffffffff|Hitem:4338::::::::60:::::::|h[Mageweave Cloth]|h|r"
            local boeLink = "|cff1eff00|Hitem:15215::::::::60:::::::|h[Slow BoE Blade]|h|r"
            local bopLink = "|cff0070dd|Hitem:9470::::::::60:::::::|h[Bad Mojo Mask]|h|r"
            e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
            e.state.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clamLink, quality = 1, icon = 134433, sellPrice = 0, bindType = 0, classID = 15 }
            e.state.items[4338] = { id = 4338, name = "Mageweave Cloth", link = clothLink, quality = 1, icon = 132892, sellPrice = 250, bindType = 0, classID = 7 }
            e.state.items[15215] = { id = 15215, name = "Slow BoE Blade", link = boeLink, quality = 2, icon = 135274, sellPrice = 10000, bindType = 2, classID = 2 }
            e.state.items[9470] = { id = 9470, name = "Bad Mojo Mask", link = bopLink, quality = 3, icon = 133131, sellPrice = 15000, bindType = 1, classID = 4 }

            e.TSM_API = {
                ToItemString = function(l) return "i:" .. l:match("item:(%d+)") end,
                GetCustomPriceValue = function(src, itemStr)
                    if src == "DBRegionSaleRate" then
                        return itemStr == "i:15215" and 1 or 40 -- Slow BoE < 0.03 triggers protectTrashBoE
                    end
                    if itemStr == "i:7973" then return 20000 end   -- inflated 2g clam AH listing
                    if itemStr == "i:4338" then return 10000 end   -- 1g cloth
                    if itemStr == "i:15215" then return 50000 end  -- 5g slow BoE
                    return nil
                end,
            }
            n.Prices.OnAddonLoaded("TradeSkillMaster")
            n.Tracker.StartSession()
            e.state.bags[0].items[1] = { itemID = 7973, stackCount = 3, hyperlink = clamLink, hasLoot = true }
            e.state.bags[0].items[2] = { itemID = 4338, stackCount = 2, hyperlink = clothLink }
            e.state.bags[0].items[3] = { itemID = 15215, stackCount = 1, hyperlink = boeLink }
            e.state.bags[0].items[4] = { itemID = 9470, stackCount = 1, hyperlink = bopLink, isBound = true }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(clamLink, 3))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(clothLink, 2))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(boeLink))
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(bopLink))
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("MERCHANT_SHOW")

            n.Window.Show("session")
            local p = find(e, "slotRows")
            local function rowFor(id)
                for i = 1, #p.lootRows do
                    if p.lootRows[i]._entry and p.lootRows[i]._entry.id == id then return p.lootRows[i] end
                end
            end

            -- 1. Clam initially inflated at 1g 90s * 3 = 5g 70s; Right-click -> 0g ignores it cleanly!
            local clamRow = rowFor(7973)
            assert(clamRow)
            eq(clamRow._entry.totalValue, 57000)
            clamRow:Click("RightButton")
            local pop = e.HIVEFarmItemPriceMenu
            assert(pop and pop:IsShown(), locale .. ": right-click opens popover")
            assert(e.HIVEFarmItemPriceCatcher:IsShown(), locale .. ": dismiss catcher active")
            pop.zeroBtn:Click()
            eq(pop:IsShown(), false, locale .. ": 0g closes popover")
            clamRow = rowFor(7973)
            eq(clamRow._entry.unitValue, 0)
            eq(clamRow._entry.totalValue, 0)
            eq(clamRow._entry.source, "CUSTOM")
            eq(clamRow.src:GetText(), L.SRC_CHIP_IGNORED)
            eq(clamRow.val:GetText(), "0g")

            -- 2. Slow BoE was downgraded to Vendor (1g) by protectTrashBoE; Right-click -> Market forces AH (4g 75s)!
            local boeRow = rowFor(15215)
            eq(boeRow._entry.unitValue, 10000)
            eq(boeRow._entry.source, "VND")
            boeRow:Click("RightButton")
            pop.optMarket:Click()
            boeRow = rowFor(15215)
            eq(boeRow._entry.unitValue, 47500, locale .. ": market rule overrides protectTrashBoE")
            eq(boeRow._entry.source, "TSM")
            eq(boeRow.src:GetText(), L.SRC_CHIP_MARKET)

            -- 3. Cloth: set custom price 2g 50s via EditBox (no 5% AH cut, counted as estimate, protected at merchant!)
            local clothRow = rowFor(4338)
            clothRow:Click("RightButton")
            pop.customInput:SetText("2,5")
            pop.customInput._scripts.OnTextChanged(pop.customInput)
            eq(pop.applyBtn._disabled, false)
            pop.applyBtn:Click()
            clothRow = rowFor(4338)
            eq(clothRow._entry.unitValue, 25000, locale .. ": custom price uses exact entered copper without 5% cut")
            eq(clothRow._entry.totalValue, 50000)
            eq(clothRow._entry.source, "CUSTOM")
            eq(clothRow.src:GetText(), L.SRC_CHIP_CUSTOM)
            local stCustom = n.Tracker.GetStats()
            -- Safe gold only has BoP mask (1g 50s); custom cloth (5g) + market BoE (4g 75s) are in ahEstCopper!
            eq(stCustom.vendorCopper, 15000, locale .. ": custom price never inflates Safe gold")
            eq(stCustom.ahEstCopper, 50000 + 47500, locale .. ": custom > 0 + market sit in estimated bucket")
            -- Merchant queue: only BoP mask (15000) is eligible; custom cloth & market BoE stay protected!
            local mq = n.BagActions.ScanMerchant()
            eq(#mq, 1)
            eq(mq[1].id, 9470)

            -- 4. Cloth: switch to Vendor valuation-only -> values at 2s 50c (Safe gold), STILL NOT auto-sold at merchant!
            clothRow:Click("RightButton")
            pop.optVendor:Click()
            clothRow = rowFor(4338)
            eq(clothRow._entry.unitValue, 250)
            eq(clothRow._entry.source, "VND")
            eq(clothRow.src:GetText(), L.SRC_CHIP_VND)
            eq(#n.BagActions.ScanMerchant(), 1, locale .. ": valuation-only vendor rule never authorizes merchant auto-sell")

            -- 5. Cloth: toggle "Also offer at merchant" ON -> becomes Sale rule and enters merchant queue!
            clothRow:Click("RightButton")
            eq(pop.sellRow:IsShown(), true)
            pop.sellSwitch:Click()
            clothRow = rowFor(4338)
            eq(n.Prices.IsVendorOverride(4338, clothRow._entry.key), true)
            eq(clothRow.src:GetText(), L.SRC_CHIP_RULE)
            eq(#n.BagActions.ScanMerchant(), 2, locale .. ": enabling also-sell authorizes merchant queue")

            -- 6. BoP Mask: Market option is disabled (Soulbound)
            local bopRow = rowFor(9470)
            bopRow:Click("RightButton")
            eq(pop.optMarket._disabled, true, locale .. ": market option disabled for BoP item")
            e.HIVEFarmItemPriceCatcher._scripts.OnMouseDown(e.HIVEFarmItemPriceCatcher)
            eq(pop:IsShown(), false, locale .. ": clicking outside catcher dismisses popover")

            -- 7. Persistence across logout & reload
            e.FireEvent("PLAYER_LOGOUT")
            local e2, n2 = boot({ locale = locale, savedDB = n.db, now = e.state.now + 5 })
            e2.state.items = e.state.items
            e2.TSM_API = e.TSM_API
            n2.Prices.OnAddonLoaded("TradeSkillMaster")
            eq(n2.Prices.CountItemRules(), 3, locale .. ": clam 0g + BoE market + cloth sale rule persist")
            local qClam = n2.Prices.GetQuote(clamLink, 7973, true)
            eq(qClam.value, 0)
            eq(qClam.source, "CUSTOM")
            local qBoE = n2.Prices.GetQuote(boeLink, 15215, true)
            eq(qBoE.value, 47500)
            eq(qBoE.source, "TSM")
            eq(n2.Prices.IsVendorOverride(4338, "item:4338:0"), true)
        end
    end)

    test("Prices tab Item Rules Manager lists, edits, clears, accepts bag drops and /hf price commands", function()
        for _, locale in ipairs({ "deDE", "enUS" }) do
            local e, n = boot({ locale = locale })
            local L = n.L
            local clamLink = "|cffffffff|Hitem:7973::::::::60:::::::|h[Big-mouth Clam]|h|r"
            local orbLink = "|cffffffff|Hitem:12811::::::::60:::::::|h[Righteous Orb]|h|r"
            e.state.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clamLink, quality = 1, icon = 134433, sellPrice = 0, bindType = 0, classID = 15 }
            e.state.items[12811] = { id = 12811, name = "Righteous Orb", link = orbLink, quality = 1, icon = 134565, sellPrice = 1000, bindType = 0, classID = 7 }

            -- Slash commands preserve link casing and apply rules immediately
            n.HandleSlash("price " .. clamLink .. " 0")
            n.HandleSlash("price " .. orbLink .. " 18g 50s")
            eq(n.Prices.CountItemRules(), 2, locale .. ": slash command created both rules")
            local rClam = n.Prices.GetItemRule(7973)
            eq(rClam.mode, "custom")
            eq(rClam.copper, 0)
            local rOrb = n.Prices.GetItemRule(12811)
            eq(rOrb.mode, "custom")
            eq(rOrb.copper, 185000)

            -- Prices tab shows count button and opens Item Rules Manager
            n.Window.Show("prices")
            local pricesTab = find(e, "rulesBtn")
            eq(pricesTab.rulesBtn.label:GetText(), L.RULES_BTN_FMT:format(2))
            pricesTab.rulesBtn:Click()
            assert(pricesTab.rulesView:IsShown(), locale .. ": manager opens inside Prices tab")
            eq(pricesTab.settingsView:IsShown(), false)
            eq(pricesTab.rulesView.rows[1]._rule.id, 7973) -- alphabetical: Big-mouth Clam before Righteous Orb
            eq(pricesTab.rulesView.rows[2]._rule.id, 12811)

            -- Drag item from bags onto drop zone -> clears cursor & opens popover
            local cleared = false
            e.GetCursorInfo = function() return "item", 12811, orbLink end
            e.ClearCursor = function() cleared = true end
            pricesTab.rulesView.dropZone._scripts.OnReceiveDrag(pricesTab.rulesView.dropZone)
            eq(cleared, true, locale .. ": bag drop clears cursor")
            assert(e.HIVEFarmItemPriceMenu and e.HIVEFarmItemPriceMenu:IsShown(), locale .. ": bag drop opens popover")
            e.HIVEFarmItemPriceMenu.optMarket:Click()
            eq(n.Prices.GetItemRule(12811).mode, "market")

            -- Delete single rule with X button
            pricesTab.rulesView.rows[1].del:Click()
            eq(n.Prices.CountItemRules(), 1)

            -- Clear all requires two clicks (confirmation)
            pricesTab.rulesView.clearAllBtn:Click()
            eq(n.Prices.CountItemRules(), 1, locale .. ": first click arms Clear all confirmation")
            pricesTab.rulesView.clearAllBtn:Click()
            eq(n.Prices.CountItemRules(), 0, locale .. ": second click clears all rules")

            -- /hf price (no args) navigates directly to rules view
            pricesTab.rulesView.backBtn:Click()
            eq(pricesTab.settingsView:IsShown(), true)
            n.HandleSlash("price")
            eq(pricesTab.rulesView:IsShown(), true)

            -- /hf price <id> sell and auto
            n.HandleSlash("price 12811 sell")
            eq(n.Prices.IsVendorOverride(12811), true)
            n.HandleSlash("price 12811 auto")
            eq(n.Prices.CountItemRules(), 0)
        end
    end)

    test("Compact HUD drop row right-click opens popover out of combat and hides on combat start", function()
        local e, n = boot({ locale = "enUS" })
        local clamLink = "|cffffffff|Hitem:7973::::::::60:::::::|h[Big-mouth Clam]|h|r"
        e.state.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clamLink, quality = 1, icon = 134433, sellPrice = 0, bindType = 0, classID = 15 }
        n.HUD.SetShown(true)
        n.db.hud.showLootTicker = true
        n.Emit("HUD_CHANGED")
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clamLink))

        local hud = find(e, "runBlock")
        local row = hud.lootRows[1]
        assert(row and row._item and row._item.key == "item:7973:0")
        -- Dragging mouse off row before release (e.g. camera turn) must NOT open popover
        row._mouseOver = false
        row._scripts.OnMouseDown(row, "RightButton")
        row._scripts.OnMouseUp(row, "RightButton")
        eq(e.HIVEFarmItemPriceMenu and e.HIVEFarmItemPriceMenu:IsShown() or false, false, "mouse-off right-up never opens HUD popover")

        row._mouseOver = true
        row._scripts.OnMouseDown(row, "RightButton")
        row._scripts.OnMouseUp(row, "RightButton")
        local pop = e.HIVEFarmItemPriceMenu
        assert(pop and pop:IsShown(), "HUD right-click opens pricing popover")
        -- Switching to micro hides HUD popover
        n.HUD.SetMode("micro")
        eq(pop:IsShown(), false, "switching to micro hides HUD-opened popover")
        n.HUD.SetMode("compact")
        row._scripts.OnMouseDown(row, "RightButton")
        row._scripts.OnMouseUp(row, "RightButton")
        assert(pop:IsShown())
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(pop:IsShown(), false, "entering combat closes HUD-opened popover")

        -- Blocked while in combat
        row._scripts.OnMouseDown(row, "RightButton")
        row._scripts.OnMouseUp(row, "RightButton")
        eq(pop:IsShown(), false, "HUD right-click blocked in combat")
    end)

    test("Council R1 regressions: vendor-only BoP/low-AH protection, grey protection, combat close, validation, batch clear and variant links", function()
        local e, n = boot({ locale = "enUS" })
        local bopLink = "|cff0070dd|Hitem:9470::::::::60:::::::|h[Bad Mojo Mask]|h|r"
        local cheapLink = "|cffffffff|Hitem:2589::::::::60:::::::|h[Linen Cloth]|h|r"
        local grayLink = "|cff9d9d9d|Hitem:9999::::::::60:::::::|h[Collector Junk]|h|r"
        local epicLink = "|cffa335ee|Hitem:647::::::::60:::::::|h[Destiny]|h|r"
        local questLink = "|cffffffff|Hitem:8888::::::::60:::::::|h[Quest Relic]|h|r"
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        e.state.items[9470] = { id = 9470, name = "Bad Mojo Mask", link = bopLink, quality = 3, sellPrice = 15000, bindType = 1, classID = 4 }
        e.state.items[2589] = { id = 2589, name = "Linen Cloth", link = cheapLink, quality = 1, sellPrice = 200, bindType = 0, classID = 7 }
        e.state.items[9999] = { id = 9999, name = "Collector Junk", link = grayLink, quality = 0, sellPrice = 100, bindType = 0, classID = 15 }
        e.state.items[647] = { id = 647, name = "Destiny", link = epicLink, quality = 4, sellPrice = 50000, bindType = 2, classID = 2 }
        e.state.items[8888] = { id = 8888, name = "Quest Relic", link = questLink, quality = 1, sellPrice = 500, bindType = 0, classID = 12 }
        e.Auctionator = { API = { v1 = {
            GetAuctionPriceByItemLink = function(_, l)
                if l:find("2589", 1, true) then return 200 end -- below vendor + margin
                if l:find("9999", 1, true) then return 50000 end -- 5g RP grey item
            end,
        } } }
        n.Prices.OnAddonLoaded("Auctionator")
        n.Tracker.StartSession()
        e.state.bags[0].items[1] = { itemID = 9470, stackCount = 1, hyperlink = bopLink, isBound = true }
        e.state.bags[0].items[2] = { itemID = 2589, stackCount = 2, hyperlink = cheapLink }
        e.state.bags[0].items[3] = { itemID = 9999, stackCount = 1, hyperlink = grayLink }
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(bopLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(cheapLink, 2))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(grayLink))
        e.FireEvent("BAG_UPDATE_DELAYED")
        e.FireEvent("MERCHANT_SHOW")

        -- 1. Valuation-only vendor rule (sell = false) protects BoP AND low-AH items from auto-sell & pendingVendor
        assert(n.Tracker.SetItemRule("item:9470:0", 9470, "vendor", nil, false, bopLink))
        assert(n.Tracker.SetItemRule("item:2589:0", 2589, "vendor", nil, false, cheapLink))
        local mq = n.BagActions.ScanMerchant()
        eq(#mq, 1, "only unprotected grey item is in merchant queue")
        eq(mq[1].id, 9999)
        eq(n.BagActions.PersistSessionVendorLoot(), 0, "vendor-only rules never persist to pendingVendor")

        -- 2. Grey item with market/custom rule: uses AH price cleanly, protected from merchant AND DropJunk!
        assert(n.Tracker.SetItemRule("item:9999:0", 9999, "market", nil, false, grayLink))
        local qGray = n.Prices.GetQuote(grayLink, 9999, true)
        eq(qGray.value, 47500, "grey item with explicit market rule gets live AH value")
        eq(qGray.source, "ATR")
        eq(#n.BagActions.ScanMerchant(), 0, "grey item with market rule is protected at merchant")
        eq(n.BagActions.ScanJunk(), nil, "grey item with market rule is protected from DropJunk")
        assert(n.Tracker.SetItemRule("item:9999:0", 9999, "custom", 25000, false, grayLink))
        eq(#n.BagActions.ScanMerchant(), 0, "grey item with custom rule is protected at merchant")
        eq(n.BagActions.ScanJunk(), nil, "grey item with custom rule is protected from DropJunk")

        -- 3. Invalid SetItemRule calls never destroy an existing valid rule
        local okBad, errBad = n.Prices.SetItemRule(9999, "item:9999:0", "custom", -50, false)
        eq(okBad, false)
        eq(errBad, "invalid")
        eq(n.Prices.GetItemRule(9999).copper, 25000, "existing custom rule intact after invalid mutation")

        -- 4. Central BoP/sellability validation blocks market on BoP and sell on Epic/Quest/0c
        local okBoP, errBoP = n.Tracker.SetItemRule("item:9470:0", 9470, "market", nil, false, bopLink)
        eq(okBoP, false)
        eq(errBoP, "bound")
        local okEpic, errEpic = n.Tracker.SetItemRule("item:647:0", 647, "vendor", nil, true, epicLink)
        eq(okEpic, false)
        eq(errEpic, "unsellable")
        local okQuest, errQuest = n.Tracker.SetItemRule("item:8888:0", 8888, "vendor", nil, true, questLink)
        eq(okQuest, false)
        eq(errQuest, "unsellable")

        -- 5. Window-opened popover + catcher ALSO close on PLAYER_REGEN_DISABLED
        n.Window.Show("session")
        local p = find(e, "slotRows")
        p.lootRows[1]:Click("RightButton")
        assert(e.HIVEFarmItemPriceMenu:IsShown() and e.HIVEFarmItemPriceCatcher:IsShown())
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false, "window popover closes on combat start")
        eq(e.HIVEFarmItemPriceCatcher:IsShown(), false, "fullscreen catcher hides on combat start")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")

        -- 6. Batch ClearAllItemRules emits PRICES_UPDATED exactly once
        local emits = 0
        n.On("PRICES_UPDATED", function() emits = emits + 1 end)
        eq(n.Prices.ClearAllItemRules(), 3)
        eq(emits, 1, "ClearAllItemRules emits PRICES_UPDATED exactly once")
        eq(n.Prices.CountItemRules(), 0)

        -- 7. Legacy variant vendorOverride does not inherit suffixless base link in ListItemRules
        local baseSword = "|cff1eff00|Hitem:15215::::::::60:::::::|h[Sword]|h|r"
        e.state.items[15215] = { id = 15215, name = "Sword", link = baseSword, quality = 2, sellPrice = 8000, bindType = 2, classID = 2 }
        n.db.prices.vendorOverrides["item:15215:-18"] = true
        local listed = n.Prices.ListItemRules()
        eq(#listed, 1)
        eq(listed[1].ruleKey, "item:15215:-18")
        eq(listed[1].link, nil, "legacy variant rule never receives wrong :0 base link")

        -- 8. ForcedVendor cleared cleanly when ToggleVendorOverride turns ON and later cleared from manager
        n.Tracker.ToggleForceVendorItem("item:2589:0")
        eq(n.db.session.items["item:2589:0"].forcedVendor, true)
        assert(n.Tracker.ToggleVendorOverride("item:2589:0", 2589))
        eq(n.db.session.items["item:2589:0"].forcedVendor, nil, "enabling sale rule clears session forcedVendor")
        n.Prices.ClearItemRuleByKey(2589)
        eq(n.db.session.items["item:2589:0"].forcedVendor, nil, "clearing rule leaves no stale forcedVendor behind")
    end)

    test("Council R2 regressions: vendor-only skips DE, ESC keeps Window open, multi-char forcedVendor, combat guard, cold cache & junk refresh", function()
        local e, n = boot({ locale = "enUS", enchanter = true })
        local wandLink = "|cff1eff00|Hitem:20003::::::::60:::::::|h[Green Wand]|h|r"
        local grayLink = "|cff9d9d9d|Hitem:9999::::::::60:::::::|h[Collector Junk]|h|r"
        e.state.items[20003] = { id = 20003, name = "Green Wand", link = wandLink, quality = 2, itemLevel = 55, sellPrice = 5000, bindType = 2, classID = 2 }
        e.state.items[9999] = { id = 9999, name = "Collector Junk", link = grayLink, quality = 0, sellPrice = 100, bindType = 0, classID = 15 }
        e.state.bags[0] = { slots = 2, bagType = 0, items = {} }
        e.Auctionator = { API = { v1 = {
            GetAuctionPriceByItemLink = function(_, l)
                if l:find("20003", 1, true) then return 10000 end
                if l:find("9999", 1, true) then return 40000 end
            end,
            GetDisenchantPriceByItemLink = function() return 40000 end,
        } } }
        n.Prices.OnAddonLoaded("Auctionator")
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(wandLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(grayLink))
        e.state.bags[0].items[1] = { itemID = 20003, stackCount = 1, hyperlink = wandLink }
        e.state.bags[0].items[2] = { itemID = 9999, stackCount = 1, hyperlink = grayLink }
        e.FireEvent("BAG_UPDATE_DELAYED")

        -- 1. Valuation-only vendor rule (sell = false) also removes gear from Disenchant queue
        eq(#n.Disenchant.GetQueue(), 1)
        assert(n.Tracker.SetItemRule("item:20003:0", 20003, "vendor", nil, false, wandLink))
        eq(#n.Disenchant.GetQueue(), 0, "valuation-only vendor rule removes gear from DE queue")
        assert(n.Tracker.SetItemRule("item:20003:0", 20003, "auto"))

        -- 2. Protecting a low-bag grey item via rule immediately updates HUD junk action on PRICES_UPDATED
        local actBefore = n.BagActions.GetHudAction()
        assert(actBefore and actBefore.kind == "junk" and actBefore.item.id == 9999)
        assert(n.Tracker.SetItemRule("item:9999:0", 9999, "market", nil, false, grayLink))
        local actAfter = n.BagActions.GetHudAction()
        assert(not actAfter or actAfter.kind ~= "junk", "PRICES_UPDATED clears protected grey from HUD junk action")

        -- 3. Multi-char sibling row (@2) forcedVendor is overridden and cleared when a permanent rule is applied
        local sibKey = "item:20003:0@2"
        n.db.session.items[sibKey] = {
            key = sibKey, variantKey = "item:20003:0", id = 20003, link = wandLink,
            name = "Green Wand", quality = 2, count = 1, unitValue = 5000, totalValue = 5000,
            source = "VND", forcedVendor = true, looter = 2,
        }
        assert(n.Tracker.SetItemRule("item:20003:0", 20003, "custom", 30000, false, wandLink))
        eq(n.db.session.items[sibKey].forcedVendor, nil, "sibling @2 forcedVendor cleared when permanent rule applies")
        eq(n.db.session.items[sibKey].unitValue, 30000, "sibling @2 gets new custom price immediately")

        -- 4. ESC shares UISpecialFrames slot with HIVEFarmWindow so ESC closes only popover
        n.Window.Show("session")
        local p = find(e, "slotRows")
        local function hasSpecial(name)
            for i = 1, #e.UISpecialFrames do
                if e.UISpecialFrames[i] == name then return true end
            end
            return false
        end
        eq(hasSpecial("HIVEFarmWindow"), true)
        eq(hasSpecial("HIVEFarmItemPriceMenu"), false)
        p.lootRows[1]:Click("RightButton")
        assert(e.HIVEFarmItemPriceMenu:IsShown())
        eq(hasSpecial("HIVEFarmItemPriceMenu"), true, "popover takes ESC slot while open")
        eq(hasSpecial("HIVEFarmWindow"), false, "HIVEFarmWindow stays out of ESC slot while popover is open")
        e.HIVEFarmItemPriceMenu:Hide()
        eq(hasSpecial("HIVEFarmWindow"), true, "HIVEFarmWindow restored to ESC slot when popover hides")
        eq(hasSpecial("HIVEFarmItemPriceMenu"), false)

        -- 5. Combat blocks ShowPopover from Session Window too
        e.state.combat = true
        p.lootRows[1]:Click("RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false, "window right-click blocked in combat")
        e.state.combat = false

        -- 6. Cold item cache: SetItemRule returns loading for market/sell until cached, and open popover refreshes on GET_ITEM_INFO_RECEIVED
        local okLoad, errLoad = n.Prices.SetItemRule(77777, "item:77777:0", "market")
        eq(okLoad, false)
        eq(errLoad, "loading")
        local okSellLoad, errSellLoad = n.Prices.SetItemRule(77777, "item:77777:0", "vendor", nil, true)
        eq(okSellLoad, false)
        eq(errSellLoad, "loading")
        assert(n.ItemRules.ShowPopover(p.lootRows[1], { id = 77777, key = "item:77777:0" }, false))
        eq(e.HIVEFarmItemPriceMenu.optMarket._disabled, false)
        e.state.items[77777] = { id = 77777, name = "Bound Relic", quality = 3, sellPrice = 9000, bindType = 1, classID = 4 }
        e.FireEvent("GET_ITEM_INFO_RECEIVED", 77777, true)
        eq(e.HIVEFarmItemPriceMenu.optMarket._disabled, true, "open popover re-resolves BoP state on GET_ITEM_INFO_RECEIVED")
        eq(e.HIVEFarmItemPriceMenu.sellRow:IsShown(), true, "open popover shows merchant sell switch once sellPrice loads")
        e.HIVEFarmItemPriceMenu:Hide()
    end)

    test("Custom price overrides Demonic Rune proxy and 0g custom price skips Disenchant", function()
        local e, n = boot({ locale = "enUS", enchanter = true })
        local runeLink = "|cffffffff|Hitem:12662::::::::60:::::::|h[Demonic Rune]|h|r"
        local darkLink = "|cffffffff|Hitem:20520::::::::60:::::::|h[Dark Rune]|h|r"
        local gearLink = "|cff1eff00|Hitem:20003::::::::60:::::::|h[Green Wand]|h|r"
        e.state.items[12662] = { id = 12662, name = "Demonic Rune", link = runeLink, quality = 1, sellPrice = 0, bindType = 1, classID = 0 }
        e.state.items[20520] = { id = 20520, name = "Dark Rune", link = darkLink, quality = 1, sellPrice = 0, bindType = 0, classID = 0 }
        e.state.items[20003] = { id = 20003, name = "Green Wand", link = gearLink, quality = 2, itemLevel = 55, sellPrice = 5000, bindType = 2, classID = 2 }
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        e.Auctionator = { API = { v1 = {
            GetAuctionPriceByItemLink = function(_, l)
                if l:find("20520", 1, true) then return 80000 end
                if l:find("20003", 1, true) then return 10000 end
            end,
            GetDisenchantPriceByItemLink = function() return 40000 end,
        } } }
        n.Prices.OnAddonLoaded("Auctionator")
        n.db.prices.demonicRuneAsDarkRune = true
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(runeLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(gearLink))
        e.state.bags[0].items[1] = { itemID = 20003, stackCount = 1, hyperlink = gearLink }
        e.FireEvent("BAG_UPDATE_DELAYED")

        eq(n.Tracker.GetStats().demonicRuneCopper, 80000)
        eq(#n.Disenchant.GetQueue(), 1)

        -- Custom 3g on Demonic Rune replaces 8g Dark Rune proxy cleanly
        n.Tracker.SetItemRule("item:12662:0", 12662, "custom", 30000, false, runeLink)
        eq(n.Tracker.GetStats().demonicRuneCopper, 0)
        eq(n.db.session.items["item:12662:0"].unitValue, 30000)

        -- Custom 0g on gear removes it from Disenchant queue; custom 5g beats 3g 80s DE so DE stays empty
        n.Tracker.SetItemRule("item:20003:0", 20003, "custom", 0, false, gearLink)
        eq(#n.Disenchant.GetQueue(), 0, "0g custom rule skips disenchant queue")
        n.Tracker.SetItemRule("item:20003:0", 20003, "custom", 50000, false, gearLink)
        eq(#n.Disenchant.GetQueue(), 0, "5g custom price beats 3g 80s DE")
        n.Tracker.SetItemRule("item:20003:0", 20003, "custom", 10000, false, gearLink)
        eq(#n.Disenchant.GetQueue(), 1, "DE (3g 80s) beats 1g custom price")
    end)

    test("Council R3 regressions: grey Shift-click sell rule, ZF combine with rules, cold-cache Shift-click & HUD popover on Window.Show", function()
        local e, n = boot({ locale = "enUS", enchanter = true, class = "MAGE", level = 60 })
        local grayLink = "|cff9d9d9d|Hitem:4018::::::::60:::::::|h[Whetted Claymore]|h|r"
        local clamLink = "|cffffffff|Hitem:7973::::::::60:::::::|h[Big-mouth Clam]|h|r"
        local sangLink = "|cff0070dd|Hitem:9379::::::::60:::::::|h[Sang'thraze the Deflector]|h|r"
        local jangLink = "|cff0070dd|Hitem:11086::::::::60:::::::|h[Jang'thraze the Protector]|h|r"
        local sulLink = "|cffa335ee|Hitem:9372::::::::60:::::::|h[Sul'thraze the Lasher]|h|r"
        e.state.items[4018] = { id = 4018, name = "Whetted Claymore", link = grayLink, quality = 0, sellPrice = 6372, bindType = 0, classID = 2 }
        e.state.items[7973] = { id = 7973, name = "Big-mouth Clam", link = clamLink, quality = 1, sellPrice = 0, bindType = 0, classID = 15 }
        e.state.items[9379] = { id = 9379, name = "Sang'thraze the Deflector", link = sangLink, quality = 3, itemLevel = 50, sellPrice = 26383, bindType = 1, classID = 2 }
        e.state.items[11086] = { id = 11086, name = "Jang'thraze the Protector", link = jangLink, quality = 3, itemLevel = 50, sellPrice = 22100, bindType = 1, classID = 2 }
        e.state.items[9372] = { id = 9372, name = "Sul'thraze the Lasher", link = sulLink, quality = 4, itemLevel = 55, sellPrice = 58000, bindType = 1, classID = 2 }
        e.state.bags[0] = { slots = 16, bagType = 0, items = {} }
        e.Auctionator = { API = { v1 = {
            GetDisenchantPriceByItemLink = function() return 25000 end,
        } } }
        n.Prices.OnAddonLoaded("Auctionator")
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(grayLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(clamLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(sangLink))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(jangLink))
        e.state.bags[0].items[1] = { itemID = 4018, stackCount = 1, hyperlink = grayLink }
        e.state.bags[0].items[2] = { itemID = 9379, stackCount = 1, hyperlink = sangLink, isBound = true }
        e.state.bags[0].items[3] = { itemID = 11086, stackCount = 1, hyperlink = jangLink, isBound = true }
        e.FireEvent("BAG_UPDATE_DELAYED")

        -- 1. Grey Shift-click sets a true sell rule (vendorOverrides), NOT a protection-only vendor rule
        local onGrey, errGrey = n.Tracker.ToggleVendorOverride("item:4018:0", 4018)
        eq(onGrey, true)
        eq(errGrey, nil)
        local gr = n.Prices.GetItemRule(4018, "item:4018:0")
        eq(gr and gr.mode, "vendor")
        eq(gr and gr.sell, true, "sellable grey Shift-click enables sell rule instead of protecting it")
        e.state.merchantOpen = true
        e.FireEvent("MERCHANT_SHOW")
        local greyQueued = false
        for _, item in ipairs(n.BagActions.GetMerchantQueue()) do
            if item.id == 4018 then greyQueued = true end
        end
        eq(greyQueued, true, "grey with Shift-click sell rule stays in merchant queue")
        e.state.merchantOpen = false
        e.FireEvent("MERCHANT_CLOSED")

        -- 2. ZF swords combine does NOT hang in waiting when one sword has vendor_sell or 0g rule
        n.db.session.items["item:9379:0"].hadDE = true
        n.db.session.items["item:11086:0"].hadDE = true
        assert(n.Tracker.SetItemRule("item:9379:0", 9379, "vendor", nil, true, sangLink))
        e.FireEvent("BAG_UPDATE_DELAYED")
        local act = n.BagActions.GetHudAction()
        assert(act and act.kind == "combine", "vendor_sell rule on ZF sword does not stall combine in waiting")
        assert(n.Tracker.SetItemRule("item:9379:0", 9379, "custom", 0, false, sangLink))
        e.FireEvent("BAG_UPDATE_DELAYED")
        act = n.BagActions.GetHudAction()
        assert(act and act.kind == "combine", "0g custom rule on ZF sword does not stall combine in waiting")

        -- 3. Cold-cache ToggleVendorOverride returns false, "loading" without writing a dead override
        local onCold, errCold = n.Prices.ToggleVendorOverride(88888, "item:88888:0")
        eq(onCold, false)
        eq(errCold, "loading")
        eq(n.Prices.GetItemRule(88888, "item:88888:0"), nil)

        -- 4. Unsellable 0c clam shows valuation hint before Shift-click and clear hint after
        n.Window.Show("session")
        local p = find(e, "slotRows")
        local clamRow
        for _, r in ipairs(p.lootRows) do
            if r._entry and r._entry.id == 7973 then clamRow = r; break end
        end
        assert(clamRow)
        clamRow._scripts.OnEnter(clamRow)
        eq(select(2, p.LootHints(clamRow._entry)), n.L.TIP_ACT_VENDOR_RULE, "0c clam shows valuation hint instead of sale hint before Shift-click")
        e.state.shiftDown = true
        clamRow:Click()
        e.state.shiftDown = false
        eq(select(2, p.LootHints(clamRow._entry)), n.L.TIP_ACT_VENDOR_RULE_CLEAR, "0c clam shows neutral vendor rule clear hint after Shift-click")

        -- 5. Opening Window.Show() closes a HUD-opened popover cleanly without duplicate UISpecialFrames
        e.HIVEFarmWindow:Hide()
        assert(n.ItemRules.ShowPopover(e.HIVEFarmHUD, { id = 4018, key = "item:4018:0" }, true))
        assert(e.HIVEFarmItemPriceMenu:IsShown())
        n.Window.Show("session")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false, "Window.Show closes HUD-opened popover")
        local popSpecial = 0
        for i = 1, #e.UISpecialFrames do
            if e.UISpecialFrames[i] == "HIVEFarmItemPriceMenu" then popSpecial = popSpecial + 1 end
        end
        eq(popSpecial, 0, "HUD popover removed cleanly from UISpecialFrames on Window.Show")

        -- 6. Popover applyRule reports loading error via ns.Print instead of failing silently
        assert(n.ItemRules.ShowPopover(p.lootRows[1], { id = 88888, key = "item:88888:0" }, false))
        local chatBefore = #e.state.chat
        e.HIVEFarmItemPriceMenu.optMarket:Click()
        assert(#e.state.chat > chatBefore, "cold-cache popover click prints loading message")
        e.HIVEFarmItemPriceMenu:Hide()

        -- 7. Shift-click on cold-cache row reports loading message in chat
        e.state.items[88888] = nil
        n.db.session.items["item:88888:0"] = {
            key = "item:88888:0", id = 88888, name = "Cold Drop", quality = 2, count = 1,
            unitValue = 0, totalValue = 0, source = "VND",
        }
        n.Emit("TRACKER_UPDATED")
        local coldRow
        for _, r in ipairs(p.lootRows) do
            if r._entry and r._entry.id == 88888 then coldRow = r; break end
        end
        assert(coldRow)
        local chatBeforeShift = #e.state.chat
        e.state.shiftDown = true
        coldRow:Click()
        e.state.shiftDown = false
        assert(#e.state.chat > chatBeforeShift, "Shift-click on cold-cache row prints loading message")

        -- 8. Ignored 0g custom drop dims value and name in compact HUD
        assert(n.Tracker.SetItemRule("item:7973:0", 7973, "custom", 0, false, clamLink))
        n.db.hud.showLootTicker = true
        n.db.hud.lootLines = 5
        n.db.hud.mode = "compact"
        n.HUD.SetShown(true)
        n.Emit("HUD_CHANGED")
        local hud = find(e, "runBlock")
        local clamHudRow
        for _, r in ipairs((hud and hud.lootRows) or {}) do
            if r:IsShown() and r._item and r._item.key == "item:7973:0" then clamHudRow = r; break end
        end
        assert(clamHudRow, "clam row visible in compact HUD")
        eq(clamHudRow.val._textColor[1], n.UI.COLOR.textDim[1], "HUD dims 0g ignored custom drop value")
        eq(clamHudRow.name._textColor[1], n.UI.COLOR.textDim[1], "HUD dims 0g ignored custom drop name")

        -- 9. Hot-update /reload resilience when ns.ItemRules is absent
        local savedItemRules = n.ItemRules
        n.ItemRules = nil
        p.lootRows[1]:Click("RightButton")
        n.Window.Show("prices")
        n.ItemRules = savedItemRules
    end)
end
