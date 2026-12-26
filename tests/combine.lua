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

    test("Broker locks on either sword cancel a pending equip or combine click", function()
        for _, worn in ipairs({ false, true }) do
            for locked = 1, worn and 1 or 2 do
                local e, n, items, btn = pair()
                if worn then equip(e, items, 16) end
                n.db.prices.priority = { "vendor", "bbb" }
                eq(n.BagActions.CanCombine(btn._target), true)
                e.BootyBayBrokerAPI = { VERSION = 1, IsPlayerLocked = function(bag, slot) return bag == 0 and slot == locked end }
                cancelled(btn)
                eq(n.BagActions.ScanCombine(), nil)
                eq(#n.BagActions.ScanMerchant(), 0)
            end
        end
    end)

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

    test("Combine button highlights ready stage distinctly from equip and cooldown stages", function()
        local e, n, items, btn = pair()
        local equipAct = n.BagActions.GetHudAction()
        eq(equipAct.item.stage, "equip")
        local equipTheme = equipAct.spec.theme
        eq(equipTheme.border, n.UI.COLOR.edge, "equip stage keeps the calm frame of every bag button")
        local equipBg = equipTheme.bg

        e.state.equipCooldowns[16] = { start = e.GetTime(), duration = 30 }
        equip(e, items, 16)
        local cdAct = n.BagActions.GetHudAction()
        eq(cdAct.item.stage, "cooldown")
        local cdTheme = cdAct.spec.theme
        eq(cdTheme.border, n.UI.COLOR.edge, "cooldown stage keeps the calm frame")
        assert(cdTheme ~= equipTheme, "cooldown uses distinct muted theme")

        -- Simulate cursor hovering over the button while cooldown finishes
        btn.IsMouseOver = function() return true end
        btn._scripts.OnEnter(btn)
        e.state.now = e.state.now + 31
        e.FireEvent("BAG_UPDATE_COOLDOWN")
        local readyAct = n.BagActions.GetHudAction()
        eq(readyAct.item.stage, "ready")
        local readyTheme = readyAct.spec.theme
        assert(readyTheme ~= equipTheme and readyTheme ~= cdTheme,
            "ready stage uses its own highlight theme")
        assert(readyTheme.borderAlpha > 0.5, "ready stage shows a resting emerald border")
        assert(readyTheme.bg[2] > equipBg[2], "ready stage shifts to emerald green")
        assert(readyTheme.border[2] > readyTheme.border[1], "ready border is emerald")
        -- Frameless mode distinguishes cooldown vs ready even while hovered
        n.db.hud.frameless = true
        e.state.equipCooldowns[16] = { start = e.GetTime(), duration = 30 }
        e.FireEvent("BAG_UPDATE_COOLDOWN")
        n.HUD.Refresh(true, e.state.now)
        btn.IsMouseOver = function() return true end
        btn._scripts.OnEnter(btn)
        local cdCol = btn.label._textColor
        e.state.now = e.state.now + 31
        e.FireEvent("BAG_UPDATE_COOLDOWN")
        n.HUD.Refresh(true, e.state.now)
        local readyCol = btn.label._textColor
        assert(readyCol and cdCol and readyCol[2] > cdCol[2] and readyCol[2] > readyCol[1],
            "frameless hover shifts distinctly to mint-emerald when ready")
        btn.IsMouseOver = function() return false end
        btn._scripts.OnLeave(btn)
        eq(btn._theme, readyTheme)
    end)

    test("Combining automatically re-equips previous weapon across main-hand, 1H+shield, off-hand and /reload", function()
        local function weaponItem(e, id, name, guid)
            local link = "|cffa335ee|Hitem:" .. id .. "::::::::60:::::::|h[" .. name .. "]|h|r"
            e.state.items[id] = { id = id, name = name, link = link, quality = 4, classID = 2, sellPrice = 50000 }
            return { itemID = id, stackCount = 1, hyperlink = link, quality = 4, isBound = true, guid = guid }
        end

        -- 1) Standard HUD equip click -> 30s cooldown -> combine -> restores 2H weapon in slot 16
        do
            local e, n, items, btn = pair()
            local _, _, sul = registerItems(e)
            local staff = weaponItem(e, 18842, "Staff of Dominance", "Item-staff-16")
            e.state.equipment[16] = staff
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            btn._scripts.OnMouseDown(btn, "LeftButton")
            btn:Click()
            -- Swap staff to bag slot 2 and Jang'thraze to equipment slot 16
            items[2], e.state.equipment[16] = e.state.equipment[16], items[2]
            e.state.equipCooldowns[16] = { start = e.GetTime(), duration = 30 }
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            e.state.now = e.state.now + 31
            e.FireEvent("BAG_UPDATE_COOLDOWN")
            n.BagActions.ShowCombineTooltip(btn)
            local tip = table.concat(e.GameTooltip.lines, " ")
            assert(tip:find("Staff of Dominance", 1, true), "ready tooltip names the weapon that will be re-equipped")

            -- Complete Call of Sul'thraze
            e.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-1", 11654)
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 11654)
            e.state.equipment[16] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-1" }
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(sul))
            e.FireEvent("BAG_UPDATE_DELAYED")

            eq(e.state.equipment[16] and e.state.equipment[16].guid, "Item-staff-16", "previous 2H re-equipped into slot 16")
            eq(items[2], nil, "previous weapon moved out of bag")
            eq(e.CursorHasItem(), false, "cursor left clean")
            eq(n.db.session.combineRestore, nil, "restore record cleaned up after success")
        end

        -- 2) 1H + Shield, manual equip, weapon moved to another bag, equipment-empty arrives BEFORE spellcast event
        do
            local e, _, items = pair()
            local _, _, sul = registerItems(e)
            local blade = weaponItem(e, 17103, "Azuresong Mageblade", "Item-blade-16")
            local shield = weaponItem(e, 17066, "Drillborer Disk", "Item-shield-17")
            e.state.equipment[16] = blade
            e.state.equipment[17] = shield
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            -- Manual equip without clicking HUD button, then move blade to bag 1 slot 3
            e.state.equipment[16], items[2] = items[2], nil
            e.state.bags[1] = { slots = 16, bagType = 0, items = { [3] = blade } }
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            -- Equipment clears BEFORE UNIT_SPELLCAST_SUCCEEDED / CHAT_MSG_LOOT arrives
            e.state.equipment[16] = nil
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            eq(e.state.equipment[16], nil, "unarmed empty slot waits for combine confirmation")

            items[1] = nil
            items[4] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-2" }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(sul))

            eq(e.state.equipment[16] and e.state.equipment[16].guid, "Item-blade-16", "1H restored from bag 1 slot 3")
            eq(e.state.equipment[17] and e.state.equipment[17].guid, "Item-shield-17", "shield in off-hand stays untouched")
            eq(e.state.bags[1].items[3], nil)
        end

        -- 3) Persists across /reload during 30s cooldown & works for off-hand (slot 17)
        do
            local e, n, items = pair()
            local _, _, sul = registerItems(e)
            local mh = weaponItem(e, 19019, "Thunderfury", "Item-mh-16")
            local oh = weaponItem(e, 19169, "Nightfall Dagger", "Item-oh-17")
            e.state.equipment[16] = mh
            e.state.equipment[17] = oh
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, true)

            items[2], e.state.equipment[17] = e.state.equipment[17], items[2]
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, true)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.FireEvent("PLAYER_LOGOUT")

            -- Reload UI with persisted SavedVariables and same equipped/bag state
            local e2, n2 = boot({ savedDB = n.db, now = e.state.now + 32, class = "PALADIN" })
            registerItems(e2)
            weaponItem(e2, 19019, "Thunderfury", "Item-mh-16")
            weaponItem(e2, 19169, "Nightfall Dagger", "Item-oh-17")
            e2.state.equipment[16] = mh
            e2.state.equipment[17] = e.state.equipment[17]
            e2.state.bags[0] = { slots = 16, bagType = 0, items = { [1] = items[1], [2] = oh } }
            e2.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e2.FireEvent("BAG_UPDATE_DELAYED")

            e2.state.equipment[17] = nil
            e2.state.bags[0].items[1] = nil
            e2.state.bags[0].items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-3" }
            e2.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-reload", 11654)
            e2.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, false)

            eq(e2.state.equipment[16] and e2.state.equipment[16].guid, "Item-mh-16", "main-hand untouched after reload")
            eq(e2.state.equipment[17] and e2.state.equipment[17].guid, "Item-oh-17", "off-hand restored after /reload")
            eq(n2.db.session.combineRestore, nil)
        end
    end)

    test("Auto-re-equip respects combat, locks, manual overrides, interrupted casts and cursor safety", function()
        local function weaponItem(e, id, name, guid)
            local link = "|cffa335ee|Hitem:" .. id .. "::::::::60:::::::|h[" .. name .. "]|h|r"
            e.state.items[id] = { id = id, name = name, link = link, quality = 4, classID = 2, sellPrice = 50000 }
            return { itemID = id, stackCount = 1, hyperlink = link, quality = 4, isBound = true, guid = guid }
        end

        -- 1) Combat + locked bag item defer restore until clear; interrupted cast does not arm
        do
            local e, _, items = pair()
            local _, _, sul = registerItems(e)
            local sword = weaponItem(e, 19364, "Ashkandi", "Item-ash-16")
            e.state.equipment[16] = sword
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            items[2], e.state.equipment[16] = e.state.equipment[16], items[2]
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            -- Interrupted cast must not arm restore
            e.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-int", 11654)
            e.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-int", 11654)
            eq(e.state.equipment[16].itemID, 11086)

            -- Combine finishes while in combat and with bag item briefly locked
            e.state.inCombat = true
            sword.isLocked = true
            e.state.equipment[16] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-4" }
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-ok", 11654)
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            eq(e.state.equipment[16], nil, "waits while in combat")

            e.state.inCombat = false
            e.FireEvent("PLAYER_REGEN_ENABLED")
            eq(e.state.equipment[16], nil, "still waits while bag item is locked")

            sword.isLocked = false
            e.FireEvent("ITEM_UNLOCKED", 0, 2)
            e.state.timers[#e.state.timers].cb()
            eq(e.state.equipment[16] and e.state.equipment[16].guid, "Item-ash-16", "re-equips once combat and lock clear")
        end

        -- 2) Manual weapon override is never clobbered
        do
            local e, n, items = pair()
            local _, _, sul = registerItems(e)
            local oldWep = weaponItem(e, 19364, "Ashkandi", "Item-old-16")
            local newWep = weaponItem(e, 19334, "The Untamed Blade", "Item-new-16")
            e.state.equipment[16] = oldWep
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            items[2], e.state.equipment[16] = e.state.equipment[16], items[2]
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            -- Combine finishes in combat; player manually equips a different weapon before restore runs
            e.state.inCombat = true
            e.state.equipment[16] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-5" }
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-man", 11654)
            e.state.equipment[16] = newWep
            e.state.inCombat = false
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            eq(e.state.equipment[16].guid, "Item-new-16", "manual weapon is preserved")
            eq(n.db.session.combineRestore, nil, "restore record cleared after manual override")
        end

        -- 3) Failed EquipCursorItem clears cursor cleanly so nothing stays stuck
        do
            local e, _, items = pair()
            local _, _, sul = registerItems(e)
            local oldWep = weaponItem(e, 19364, "Ashkandi", "Item-stuck-16")
            e.state.equipment[16] = oldWep
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            items[2], e.state.equipment[16] = e.state.equipment[16], items[2]
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            -- Failed EquipCursorItem clears cursor cleanly and schedules 0.5s retry via GetTime()
            local calls = 0
            local origEquip = e.EquipCursorItem
            e.EquipCursorItem = function(slot)
                calls = calls + 1
                if calls == 1 then return end -- attempt 1 fails, leaves item on cursor
                if calls == 2 then
                    -- attempt 2 succeeds asynchronously (clears cursor, server applies on timer/next)
                    e.ClearCursor()
                    return
                end
                origEquip(slot)
            end
            e.state.equipment[16] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-6" }
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-fail", 11654)
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)

            eq(calls, 1, "first attempt ran")
            eq(e.CursorHasItem(), false, "cursor cleared after failed equip attempt")
            eq(items[2].guid, "Item-stuck-16", "weapon remains safely in bag")

            -- Advance sub-second GetTime() by 0.5s while integer ns.Now() stays unchanged
            local mono = e.GetTime()
            e.GetTime = function() return mono + 0.5 end
            e.state.timers[#e.state.timers].cb()
            eq(calls, 2, "0.5s retry fired even within the same integer second")

            -- Another 0.5s later, attempt 3 completes the equip
            e.GetTime = function() return mono + 1.0 end
            e.state.timers[#e.state.timers].cb()
            eq(calls, 3, "async follow-up timer retried cleanly")
            eq(e.state.equipment[16] and e.state.equipment[16].guid, "Item-stuck-16", "weapon equipped on retry")
        end

        -- 4) 2H weapon in slot 16 displaced by dragging Jang'thraze into off-hand (slot 17) restores to slot 16
        do
            local e, _, items = pair()
            local _, _, sul = registerItems(e)
            local twoHand = weaponItem(e, 19364, "Ashkandi", "Item-2h-16")
            e.state.equipment[16] = twoHand
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            -- WoW moves 2H from slot 16 into bags when equipping 1H into slot 17
            e.state.equipment[16] = nil
            e.state.equipment[17] = items[2]
            items[2] = twoHand
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            e.state.equipment[17] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-7" }
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2h-oh", 11654)
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, false)

            eq(e.state.equipment[16] and e.state.equipment[16].guid, "Item-2h-16", "displaced 2H restored to slot 16")
            eq(e.state.equipment[17], nil)
        end

        -- 4b) The same swap, but the client empties slot 16 before the sword shows up in slot 17
        for _, wait in ipairs({ 1, 20 }) do
            local e, _, items = pair()
            local _, _, sul = registerItems(e)
            local twoHand = weaponItem(e, 19364, "Ashkandi", "Item-2h-late")
            e.state.equipment[16] = twoHand
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            local jang = items[2]
            e.state.equipment[16], items[5] = nil, twoHand
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.now = e.state.now + wait
            e.state.equipment[17], items[2] = jang, nil
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, true)
            e.FireEvent("BAG_UPDATE_DELAYED")
            e.state.equipment[17] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-late" }
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-late", 11654)
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, false)
            eq(e.state.equipment[16] and e.state.equipment[16].guid, wait == 1 and "Item-2h-late" or nil,
                "only a two-hander that just left comes back, after " .. wait .. "s")
        end

        -- 5) Bank close (BAG_CONTEXT_CHANGED) triggers deferred restore immediately, and stale spell-only arm disarms after 3s
        do
            local e, _, items = pair()
            local _, _, sul = registerItems(e)
            local sword = weaponItem(e, 19364, "Ashkandi", "Item-bank-16")
            e.state.equipment[16] = sword
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)

            items[2], e.state.equipment[16] = e.state.equipment[16], items[2]
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            -- Spurious spell success where sword was NOT consumed disarms after >3s
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-stale", 11654)
            e.state.now = e.state.now + 4
            e.FireEvent("BAG_UPDATE_DELAYED")
            -- Manual unequip into bag now must NOT auto-equip old weapon
            e.state.equipment[16], items[4] = nil, e.state.equipment[16]
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            eq(e.state.equipment[16], nil, "disarmed stale spell success does not misfire on later unequip")

            -- Without any event in between, taking the sword off is the first thing the addon hears
            do
                local e2, _, items2 = pair()
                registerItems(e2)
                e2.state.equipment[16] = weaponItem(e2, 19364, "Ashkandi", "Item-quiet-16")
                e2.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
                items2[2], e2.state.equipment[16] = e2.state.equipment[16], items2[2]
                e2.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
                e2.FireEvent("BAG_UPDATE_DELAYED")
                e2.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-quiet", 11654)
                e2.state.now = e2.state.now + 20
                e2.state.equipment[16], items2[4] = nil, e2.state.equipment[16]
                e2.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
                eq(e2.state.equipment[16], nil, "a sword taken off by hand brings no old weapon back")
            end

            -- Re-equip Jang'thraze and test bank close recovery
            e.state.equipment[16] = sword
            items[2] = nil
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            items[2], e.state.equipment[16] = e.state.equipment[16], items[4]
            items[4] = nil
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, true)
            e.FireEvent("BAG_UPDATE_DELAYED")

            e.FireEvent("BANKFRAME_OPENED")
            e.state.equipment[16] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-8" }
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-bank", 11654)
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            eq(e.state.equipment[16], nil, "restore pauses while bank is open")

            e.FireEvent("BANKFRAME_CLOSED")
            eq(e.state.equipment[16] and e.state.equipment[16].guid, "Item-bank-16", "closing bank immediately triggers restore")
        end
    end)

    test("Freshly combined Sul'thraze is offered in vendor loot while other epics and old copies stay protected", function()
        for _, enchanter in ipairs({ false, true }) do
            local e, n, items = pair(false, enchanter)
            local _, _, sul = registerItems(e)
            -- Add a freshly looted ordinary BoP Epic to confirm only verified combine results bypass epic protection
            local otherEpicLink = "|cffa335ee|Hitem:17104::::::::60:::::::|h[Spinal Reaper]|h|r"
            e.state.items[17104] = { id = 17104, name = "Spinal Reaper", link = otherEpicLink, quality = 4,
                classID = 2, subClassID = 1, ilvl = 65, bindType = 1, sellPrice = 95000 }
            items[4] = { itemID = 17104, stackCount = 1, hyperlink = otherEpicLink, quality = 4, isBound = true, guid = "Item-other-epic" }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(otherEpicLink))
            e.FireEvent("BAG_UPDATE_DELAYED")

            -- Forge Sul'thraze
            equip(e, items, 16)
            e.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-v", 11654)
            e.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-v", 11654)
            e.state.equipment[16] = nil
            items[1] = nil
            items[3] = { itemID = 9372, stackCount = 1, hyperlink = sul, quality = 4, isBound = true, guid = "Item-sul-sell" }
            e.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16, false)
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_CREATED_SELF:format(sul))
            e.FireEvent("BAG_UPDATE_DELAYED")

            local cands = n.BagActions.ScanMerchant()
            eq(#cands, 1, "only freshly combined Sul'thraze is offered at merchant (enchanter=" .. tostring(enchanter) .. ")")
            eq(cands[1].id, 9372)
            eq(cands[1].totalValue, 63136)
            eq(#n.Disenchant.GetQueue(), 0, "Sul'thraze is never queued for disenchant")

            -- Equipment set protects even a freshly combined Sul'thraze
            items[3].inSet = true
            eq(#n.BagActions.ScanMerchant(), 0, "equipment set protects Sul'thraze")
            items[3].inSet = false

            -- A vendor-keep or custom price rule protects Sul'thraze, while Shift-click sell rule works cleanly
            local sulKey = n.Tracker.ItemKey(sul, 9372)
            eq(n.Prices.CanUseSellRule(n.Prices.GetItemMeta(sul, 9372), 9372), true, "Sul'thraze allows sell rule")
            eq(n.Prices.CanUseSellRule(n.Prices.GetItemMeta(otherEpicLink, 17104), 17104), false, "other epics block sell rule")
            eq(n.Prices.ToggleVendorOverride(9372, sulKey), true, "Shift-click sets sell rule on Sul'thraze instead of vendor-keep")
            eq(#n.BagActions.ScanMerchant(), 1, "Shift-click sell rule keeps Sul'thraze in merchant offer")
            n.Prices.SetItemRule(9372, sulKey, "vendor", nil, false)
            eq(#n.BagActions.ScanMerchant(), 0, "vendor-keep price rule protects Sul'thraze")
            n.Prices.SetItemRule(9372, sulKey, "custom", 70000)
            eq(#n.BagActions.ScanMerchant(), 0, "custom price rule protects Sul'thraze")
            n.Prices.SetItemRule(9372, sulKey, "auto")

            -- Pressing New before visiting the vendor carries Sul'thraze into pendingVendor
            n.Tracker.ResetSession()
            local afterReset = n.BagActions.ScanMerchant()
            eq(#afterReset, 1, "Sul'thraze persists in pendingVendor across New")
            eq(afterReset[1].id, 9372)

            -- Selling at merchant actually sells Sul'thraze
            e.FireEvent("MERCHANT_SHOW")
            eq(n.BagActions.SellBatch(), 1)
            eq(e.state.soldItems[#e.state.soldItems].itemID, 9372)
            e.FireEvent("MERCHANT_CLOSED")
        end

        -- Pre-existing Sul'thraze without a combine receipt is never offered at the vendor
        local e2, n2 = boot({ now = 1700760000, class = "PALADIN" })
        local _, _, sul2 = registerItems(e2)
        e2.state.bags[0] = { slots = 16, bagType = 0, items = {
            [1] = { itemID = 9372, stackCount = 1, hyperlink = sul2, quality = 4, isBound = true, guid = "Item-old-sul" },
        } }
        n2.Tracker.StartSession()
        e2.FireEvent("BAG_UPDATE_DELAYED")
        eq(#n2.BagActions.ScanMerchant(), 0, "pre-existing Sul'thraze stays protected")
    end)
end
