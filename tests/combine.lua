return function(test, eq, boot, registerItems)
    local function pair(extra, enchanter)
        local e, n = boot({ now = 1700760000, class = "PALADIN", enchanter = enchanter })
        n.HUD.SetShown(true)
        local sang, jang = registerItems(e)
        if enchanter then
            e.state.materials = 31053
            e.TSM_API = {
                ToItemString = function(link) return link:match("item:%d+") end,
                GetCustomPriceValue = function(src)
                    if src == "Destroy" then return e.state.materials end
                end,
            }
            n.Prices.InvalidateCache()
        end
        local items = {}
        e.state.bags[0] = { slots = 16, bagType = 0, items = items }
        n.Tracker.StartSession()
        n.Tracker.StartRun(209, "Zul'Farrak", e.state.now)
        for i = 1, extra and 3 or 2 do
            local link = i == 1 and sang or jang
            items[i] = { itemID = i == 1 and 9379 or 11086, stackCount = 1, hyperlink = link,
                quality = 3, isBound = true, guid = "Item-pair-" .. i }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
        end
        e.FireEvent("BAG_UPDATE_DELAYED")
        local btn = e.HIVEFarmHUDDisenchantBtn
        eq(btn:GetAttribute("macrotext1"), "/use 0 2")
        return e, n, items, btn
    end

    local function equip(e, items, slot)
        e.state.equipment[slot], items[2] = items[2], nil
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", slot, true)
        e.FireEvent("BAG_UPDATE_DELAYED")
    end

    local function cancelled(btn)
        btn._scripts.PreClick(btn, "LeftButton")
        eq(btn:GetAttribute("type1"), nil)
        eq(btn:GetAttribute("macrotext1"), nil)
        eq(btn:IsShown(), false)
    end

    test("The combine button uses the result icon even while its texture is missing", function()
        local e, n, _, btn = pair()
        local function check(icon, expected)
            e.state.items[9372].icon = icon
            n.BagActions.ScanHudActions(true, true)
            local action = n.BagActions.GetHudAction()
            eq(action.item.resultID, 9372)
            eq(action.spec.icon, expected)
            eq(btn.spellIco:GetTexture(), expected)
            eq(btn:GetAttribute("macrotext1"), "/use 0 2", "equip target stays on Jang'thraze")
        end
        check(nil, 135350)
        check(0, 135350)
        check(134400, 135350) -- question mark
        check(123456, 123456) -- a valid icon supplied by the client takes precedence
        check(135350, 135350)
    end)

    test("A spare in the bag cannot authorize a different weapon before the equipment event", function()
        for _, slot in ipairs({ 16, 17 }) do
            local e, n, items, btn = pair(true)
            equip(e, items, slot)
            eq(btn:GetAttribute("macrotext1"), "/use " .. slot)
            eq(n.BagActions.CanCombine(btn._target), true)
            e.state.equipment[slot] = { itemID = 11111, guid = "Item-old" }
            cancelled(btn)
        end
    end)

    test("A missing inventory slot or unique result in the bank blocks a stale combine click", function()
        local e, n, items, btn = pair()
        local count = 0
        e.C_Item.GetItemCount = function(id, bank)
            if id == 9372 and bank then return count end
            return 0
        end
        eq(n.BagActions.CanCombine(btn._target), true)
        count = 1
        cancelled(btn)
        eq(n.BagActions.ScanCombine(), nil)
        eq(#n.BagActions.ScanMerchant(), 2)
        count = 0
        n.BagActions.ScanHudActions(true, true)
        eq(btn:GetAttribute("macrotext1"), "/use 0 2")
        items[4] = { itemID = 9379, guid = "Item-old", stackCount = 1, hyperlink = items[1].hyperlink }
        local get = e.C_Container.GetContainerItemInfo
        e.C_Container.GetContainerItemInfo = function(bag, slot)
            if bag ~= 0 or slot ~= 4 then return get(bag, slot) end
        end
        cancelled(btn)
    end)

    test("A combine click rechecks the disenchant quote without waiting for a price event", function()
        local e, n, items, btn = pair(false, true)
        eq(n.BagActions.CanCombine(btn._target), true)
        equip(e, items, 16)
        eq(btn:GetAttribute("macrotext1"), "/use 16")
        e.state.materials = 50000
        cancelled(btn)
        e.state.timers[#e.state.timers].cb()
        eq(#n.Disenchant.GetQueue(), 1, "only the bagged sword is eligible")
        eq(n.BagActions.GetHudAction().kind, "disenchant")
        eq(n.BagActions.ScanCombine(), nil)
        eq(#e.state.secureClicks, 0)
        btn._scripts.OnMouseDown(btn, "LeftButton")
        btn:Click()
        eq(#e.state.secureClicks, 1)
        eq(e.state.secureClicks[1].spell, 13262)
        eq(e.state.secureClicks[1].slot, 1)
    end)

    test("A loading screen or locked second ingredient must not release the pair for another action", function()
        for _, event in ipairs({ "world", "locked", "gap", "metadata", "bank" }) do
            for _, enchanter in ipairs({ false, true }) do
                local e, n, items, btn = pair(false, enchanter)
                if event == "world" then
                    e.FireEvent("PLAYER_LEAVING_WORLD")
                    e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
                else
                    if event == "locked" then items[2].isLocked = true end
                    if event == "metadata" then items[2].hyperlink = nil end
                    if event == "bank" then e.C_Item.GetItemCount = function() error("unavailable") end end
                    if event == "gap" then
                        local get = e.C_Container.GetContainerItemInfo
                        e.C_Container.GetContainerItemInfo = function(bag, slot)
                            if bag ~= 0 or slot ~= 2 then return get(bag, slot) end
                        end
                    end
                    e.FireEvent("BAG_UPDATE_DELAYED")
                end
                eq(#n.Disenchant.GetQueue(), 0, event)
                eq(btn:GetAttribute("spell1"), nil, event)
                e.FireEvent("MERCHANT_SHOW")
                eq(#n.BagActions.GetMerchantQueue(), 0, event)
                eq(n.BagActions.SellBatch(), 0, event)
                eq(#e.state.soldItems, 0)
                if event == "locked" then
                    items[2].isLocked = false
                    e.FireEvent("BAG_UPDATE_DELAYED")
                    e.FireEvent("MERCHANT_CLOSED")
                    eq(n.BagActions.GetHudAction().kind, "combine")
                end
            end
        end
    end)

    test("A late price for the other sword cannot bypass the combine hold on a DE click", function()
        local e, n, _, btn = pair(false, true)
        local price = 33000
        e.TSM_API.GetCustomPriceValue = function(src, id)
            if src == "Destroy" then return id == "item:9379" and 34000 or price end
        end
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.GetHudAction().kind, "disenchant")
        eq(n.Disenchant.GetQueue()[1].id, 9379)
        -- The displayed quote on Sang is unchanged. Jang's lower price
        -- alone makes the pair worth more than the two material values.
        price = 10000
        btn:Click()
        eq(#e.state.secureClicks, 0)
        e.state.timers[#e.state.timers].cb()
        eq(n.BagActions.GetHudAction().kind, "combine")
        eq(btn:GetAttribute("spell1"), nil)
        btn._scripts.OnMouseDown(btn, "LeftButton")
        btn:Click()
        eq(#e.state.secureClicks, 1)
        eq(e.state.secureClicks[1].macro, "/use 0 2")
    end)

    test("Only the equip cooldown counts and the corpse run hides the action until re-entry", function()
        local e, n, items, btn = pair()
        equip(e, items, 16)
        e.GetInventoryItemCooldown = function() return e.GetTime(), 1.5, 1, true end
        e.FireEvent("BAG_UPDATE_COOLDOWN")
        eq(n.BagActions.GetHudAction().item.stage, "ready")
        n.Tracker.PauseRunForCorpse()
        eq(n.BagActions.GetHudAction(), nil)
        eq(btn:GetAttribute("macrotext1"), nil)
        n.Tracker.ResumeRun()
        eq(btn:GetAttribute("macrotext1"), "/use 16")
        e.GetInventoryItemCooldown = function() return e.GetTime(), 30, 1, false end
        e.FireEvent("BAG_UPDATE_COOLDOWN")
        eq(n.BagActions.GetHudAction().item.stage, "cooldown")
        eq(btn:GetAttribute("macrotext1"), nil)
    end)

    test("Pressing during cooldown never forges on release after the timer expires", function()
        for _, event in ipairs({ "tick", "event" }) do
            local e, n, items, btn = pair()
            e.state.equipCooldowns[16] = { start = e.GetTime(), duration = 1 }
            equip(e, items, 16)
            eq(btn:GetAttribute("type1"), nil)
            btn._scripts.OnMouseDown(btn, "LeftButton")
            btn:Click()
            eq(btn._pressedItem, nil)
            btn._scripts.OnMouseDown(btn, "LeftButton")
            e.state.now = e.state.now + 2
            if event == "tick" then n.HUD.Refresh(true, e.state.now)
            else e.FireEvent("BAG_UPDATE_COOLDOWN") end
            eq(btn:GetAttribute("macrotext1"), "/use 16")
            btn:Click()
            eq(#e.state.secureClicks, 0)
            eq(btn:IsShown(), false)
            e.state.timers[#e.state.timers].cb()
            eq(btn:IsShown(), true)
            btn._scripts.OnMouseDown(btn, "LeftButton")
            btn:Click()
            eq(#e.state.secureClicks, 1)
            eq(e.state.secureClicks[1].macro, "/use 16")
        end
    end)

    test("A missing, unreadable or still active weapon cooldown cannot arm the forge button", function()
        for _, state in ipairs({ "error", "secret", "partial", "fraction" }) do
            local e, n, items, btn = pair()
            equip(e, items, 16)
            local original = e.GetInventoryItemCooldown
            local hidden = {}
            e.state.secretValues[hidden] = true
            e.GetInventoryItemCooldown = function()
                if state == "error" then error("loading") end
                if state == "secret" then return hidden, hidden, 1, hidden end
                if state == "partial" then return nil, 30, 1 end
                return e.GetTime() - 29.97, 30, 1
            end
            btn:Click()
            eq(#e.state.secureClicks, 0, state)
            e.state.timers[#e.state.timers].cb()
            eq(btn:GetAttribute("macrotext1"), nil)
            eq(n.BagActions.HasCombineCooldown(), true)
            eq(#n.BagActions.ScanMerchant(), 0)
            n.BagActions.ShowCombineTooltip(btn)
            local tooltip = table.concat(e.GameTooltip.lines, " ")
            if state == "fraction" then eq(n.BagActions.GetHudAction().item.cooldownRem, 1)
            else assert(tooltip:find(n.L.COMBINE_TIP_CHECK, 1, true)) end
            e.GetInventoryItemCooldown = original
            e.FireEvent("BAG_UPDATE_COOLDOWN")
            eq(btn:GetAttribute("macrotext1"), "/use 16")
        end
    end)

    test("Returning the sword to the bag keeps the pair off the merchant button during the swap", function()
        local e, n, items = pair()
        equip(e, items, 16)
        e.FireEvent("MERCHANT_SHOW")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        items[2], e.state.equipment[16] = e.state.equipment[16], nil
        e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
        eq(#n.BagActions.GetMerchantQueue(), 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n.BagActions.GetMerchantQueue(), 0)
        e.FireEvent("MERCHANT_CLOSED")
        eq(n.BagActions.GetHudAction().item.stage, "equip")
    end)

    test("A hardware click before either equipment event cannot release the other sword", function()
        for _, returning in ipairs({ true, false }) do
            for _, enchanter in ipairs({ true, false }) do
                local e, n, items, btn = pair(false, enchanter)
                if returning then
                    equip(e, items, 16)
                    items[2], e.state.equipment[16] = e.state.equipment[16], nil
                else
                    e.state.equipment[16], items[2] = items[2], nil
                end
                eq(#n.BagActions.ScanMerchant(), 0, "between the move and the event")
                eq(#n.Disenchant.Scan(true), 0)
                btn:Click()
                eq(#e.state.secureClicks, 0)
                e.state.timers[#e.state.timers].cb()
                eq(#n.Disenchant.GetQueue(), 0)
                eq(btn:GetAttribute("spell1"), nil)
                eq(#n.BagActions.ScanMerchant(), 0)
                e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, not returning)
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(btn:GetAttribute("macrotext1"), returning and "/use 0 2" or "/use 16")
            end
        end
    end)

    test("An entire bag can return after the loading timer without exposing the other sword", function()
        for _, enchanter in ipairs({ false, true }) do
            for _, index in ipairs({ 1, 2 }) do
                local e, n, items, btn = pair(false, enchanter)
                local moved = items[index]
                local bag = { slots = 16, bagType = 0, items = { moved } }
                e.state.bags[1], items[index] = bag, nil
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(n.BagActions.GetHudAction().kind, "combine")
                e.FireEvent("PLAYER_LEAVING_WORLD")
                bag.items[1] = nil
                e.FireEvent("PLAYER_ENTERING_WORLD", false, false)
                e.state.now = e.state.now + 3
                for _, t in ipairs(e.state.timers) do if t.delay == 1 then t.cb() end end
                eq(n.LootIdentity.Loading(moved.guid), true)
                eq(#n.Disenchant.GetQueue(), 0)
                eq(#n.BagActions.ScanMerchant(), 0)
                eq(btn:GetAttribute("spell1"), nil)
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(#n.Disenchant.GetQueue(), 0)
                eq(#n.BagActions.ScanMerchant(), 0)
                bag.items[1] = moved
                e.FireEvent("BAG_UPDATE_DELAYED")
                eq(n.BagActions.GetHudAction().kind, "combine")
                eq(btn:GetAttribute("macrotext1"), index == 2 and "/use 1 1" or "/use 0 2")
            end
        end
    end)

    test("A confirmed removal outside loading releases the remaining sword only after reconciliation", function()
        for _, enchanter in ipairs({ true, false }) do
            local e, n, items = pair(false, enchanter)
            items[2] = nil
            eq(#n.BagActions.ScanMerchant(), 0)
            eq(#n.Disenchant.Scan(true), 0)
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.BagActions.GetCombineHold(true), nil)
            eq(n.LootIdentity.HasCombineReceipt(11086), false)
            if enchanter then eq(n.Disenchant.GetQueue()[1].id, 9379)
            else eq(n.BagActions.ScanMerchant()[1].id, 9379) end
        end
    end)

    test("A cancelled DE click refreshes all offers, including a different pair of swords", function()
        for _, withPair in ipairs({ false, true }) do
            local e, n, items, btn = pair(false, true)
            if not withPair then
                items[1], items[2] = nil, nil
                n.Tracker.ResetSession(true)
            end
            local cheap = false
            e.TSM_API.GetCustomPriceValue = function(src, id)
                if src ~= "Destroy" then return end
                if id == "item:10050" or id == "item:10051" then return cheap and 3000 or 45000 end
                return cheap and 20000 or 40000
            end
            for i = 3, withPair and 3 or 4 do
                local id = 10047 + i
                local link = "|cff1eff00|Hitem:" .. id .. "::::::::60:::::::|h[Green gear]|h|r"
                e.state.items[id] = { id = id, name = "Green gear", link = link, quality = 2,
                    classID = 4, subClassID = 1, ilvl = 50, bindType = 1, sellPrice = 5000 }
                items[i] = { itemID = id, stackCount = 1, hyperlink = link, quality = 2, isBound = true, guid = "Item-green-" .. i }
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(link))
            end
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.Disenchant.GetQueue()[1].id, 10050)
            cheap = true
            btn:Click()
            eq(#e.state.secureClicks, 0)
            e.state.timers[#e.state.timers].cb()
            eq(#n.Disenchant.GetQueue(), 0)
            eq(btn:GetAttribute("spell1"), nil)
            if withPair then eq(n.BagActions.GetHudAction().kind, "combine")
            else eq(n.BagActions.GetHudAction(), nil) end
        end
    end)

    test("An equipment set saved during the cooldown protects the equipped sword", function()
        local e, n, items, btn = pair()
        equip(e, items, 16)
        e.C_EquipmentSet = {
            GetEquipmentSetIDs = function() return { 13 } end,
            GetItemIDs = function(id) if id == 13 then return { [17] = 11086 } end end,
        }
        cancelled(btn)
        eq(n.BagActions.ScanCombine(), nil)
    end)

    test("A bag event refreshes material prices for the held pair before the next click", function()
        local e, n = pair(false, true)
        e.state.materials = 50000
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.GetCombineHold(true), nil)
        eq(n.BagActions.GetHudAction().kind, "disenchant")
        eq(#n.Disenchant.GetQueue(), 2)
    end)

    test("Resuming after a bag event restores the current sword action", function()
        for _, worn in ipairs({ true, false }) do
            local e, n, items, btn = pair()
            if worn then equip(e, items, 16) end
            n.Tracker.PauseSession()
            e.FireEvent("BAG_UPDATE_DELAYED")
            eq(n.BagActions.GetHudAction(), nil)
            n.Tracker.StartSession()
            eq(btn:GetAttribute("macrotext1"), worn and "/use 16" or "/use 0 2")
        end
    end)

    test("Junk deletion rechecks grey gear for saved outfits, enchants and complete data", function()
        for _, kind in ipairs({ "outfit", "enchant", "missing" }) do
            local e, n = boot()
            local link = "|cff9d9d9d|Hitem:2001::::::::60:::::::|h[Old Sword]|h|r"
            local item = { itemID = 2001, stackCount = 1, hyperlink = link, quality = 0, guid = "Item-grey" }
            e.state.items[2001] = { id = 2001, name = "Old Sword", link = link, quality = 0, classID = 2,
                bindType = 0, sellPrice = 60 }
            e.state.bags[0] = { slots = 3, bagType = 0, items = { item } }
            local cand = assert(n.BagActions.ScanJunk())
            if kind == "outfit" then item.inSet = true
            elseif kind == "enchant" then item.hyperlink = link:gsub("2001::", "2001:99:")
            else
                local get = n.Prices.GetItemMeta
                n.Prices.GetItemMeta = function(...)
                    local meta = get(...)
                    meta.saleDataReady = false
                    return meta
                end
            end
            eq(n.BagActions.ScanJunk(), nil, kind)
            eq(n.BagActions.DropJunk(cand), false, kind)
            eq(#e.state.deletedItems, 0)
        end
    end)

    test("A delayed layout callback cannot restore a macro over the junk action", function()
        local e, n, items, btn = pair()
        n.HUD.SetMode("compact")
        local slot
        for _, f in ipairs(e.state.frames) do
            if f.goalRow and f.lootRows and f.runIco then slot = f.deSlot end
        end
        local left = slot.GetLeft
        slot.GetLeft = function() return nil end
        n.HUD.Refresh()
        local retry = e.state.timers[#e.state.timers]
        eq(retry.delay, 0)
        slot.GetLeft = left
        local link = "|cff9d9d9d|Hitem:2001::::::::60:::::::|h[Junk]|h|r"
        e.state.items[2001] = { id = 2001, name = "Junk", link = link, quality = 0,
            classID = 15, bindType = 0, sellPrice = 60 }
        items[3] = { itemID = 2001, stackCount = 1, hyperlink = link, quality = 0, guid = "Item-grey" }
        e.state.bags[0].slots = 5
        e.FireEvent("BAG_UPDATE_DELAYED")
        eq(n.BagActions.GetHudAction().kind, "junk")
        eq(btn:IsShown(), false)
        retry.cb()
        eq(btn:IsShown(), false)
        eq(btn:GetAttribute("macrotext1"), nil)
    end)

    test("A delayed creation message on the corpse run credits the origin exactly once", function()
        local e, n = boot({ now = 1700760000, class = "PALADIN" })
        local sang, jang, sul = registerItems(e)
        n.Tracker.StartSession()
        e.state.inInstance, e.state.instanceType, e.state.instanceID, e.state.instanceName = true, "party", 209, "Zul'Farrak"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(sang))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(jang))
        e.state.now = e.state.now + 120
        n.Tracker.PauseRunForCorpse()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(sul))
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_PUSHED_SELF:format(sul))
        n.Tracker.ResumeRun()
        n.Tracker.FinishRun()
        eq(n.db.runHistory[1].copper, 63136)
        eq(n.Tracker.GetStats().itemCopper, 63136)
    end)

    test("Ordinary loot never probes sword metadata or scans the recipe ledger", function()
        local e, n = boot()
        local sang = registerItems(e)
        local probes, get = 0, e.C_Item.GetItemInfo
        e.C_Item.GetItemInfo = function(query)
            if query == 11086 then probes = probes + 1 end
            return get(query)
        end
        n.Tracker.StartSession()
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(sang))
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.BagActions.ScanMerchant()
        eq(probes, 0)
        eq(n.Tracker.GetSessionCombineRecipes(), nil)
        local a, x = pair()
        a.FireEvent("PLAYER_LOGOUT")
        local _, y = boot({ savedDB = x.db, now = a.state.now + 3 })
        assert(y.Tracker.GetSessionCombineRecipes())
        y.Tracker.RemoveItem("item:9379:0")
        eq(y.Tracker.GetSessionCombineRecipes(), nil)
        x.Tracker.ResetSession()
        eq(x.Tracker.GetSessionCombineRecipes(), nil)
    end)
end
