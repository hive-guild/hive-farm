-- Data bars (Titan Panel, XIV Databar, ChocolateBar, EllesmereUI) read one LibDataBroker object.
return function(test, eq, boot)
    -- The library as the bars bring it along: a data object that tells them about every changed value.
    local function bar(changes)
        local objects = {}
        local lib = {}
        function lib:NewDataObject(name, values)
            if objects[name] then return nil end
            objects[name] = setmetatable({}, {
                __index = values,
                __newindex = function(_, key, value)
                    if values[key] == value then return end
                    values[key] = value
                    changes[#changes + 1] = key .. "=" .. tostring(value)
                end,
            })
            return objects[name]
        end
        return function(name, silent)
            assert(silent, "a missing library is no error")
            return name == "LibDataBroker-1.1" and lib or nil
        end, objects
    end

    local function tick(e, seconds)
        e.state.now = e.state.now + seconds
        for _, t in ipairs(e.state.tickers) do t.cb() end
    end

    test("A data bar shows gold per hour, follows the session and offers the minimap button's clicks and tooltip", function()
        for _, locale in ipairs({ "enUS", "deDE" }) do
            local changes = {}
            local stub, objects = bar(changes)
            local e, n = boot({ locale = locale, globals = { LibStub = stub } })
            local L, obj = n.L, objects["HIVE Farm"]
            assert(obj, "one object under the addon's name")
            eq(obj.type, "data source")
            eq(obj.tocname, "HIVEFarm")
            eq(obj.text, L.READY)
            n.Tracker.StartSession()
            e.state.now = e.state.now + 1800
            e.FireEvent("CHAT_MSG_MONEY", locale == "deDE" and "Ihr plündert 30 Gold." or "You loot 30 Gold.")
            eq(obj.text, "60g" .. L.GPH_SUFFIX)
            tick(e, 1800)
            eq(obj.text, "30g" .. L.GPH_SUFFIX, "and moves with the clock")
            local before = #changes
            tick(e, 1)
            eq(#changes, before, "the bar is left alone while the text stays the same")
            n.Tracker.PauseSession()
            eq(obj.text, "30g" .. L.GPH_SUFFIX .. " · " .. L.PAUSED)
            -- The bar owns the tooltip: lines only, no owner, no Show
            local tip = e.GameTooltip
            tip:ClearLines()
            tip.SetOwner = function() error("the bar places it") end
            tip.Show = function() error("the bar shows it") end
            obj.OnTooltipShow(tip)
            local text = table.concat(tip.lines, "\n")
            assert(text:find("HIVE Farm", 1, true) and text:find(L.TIP_MINIMAP_EARNINGS, 1, true), text)
            assert(not text:find(L.TIP_KEY_DRAG, 1, true), "nothing to drag there")
            local shown = n.db.hud.shown
            obj.OnClick({}, "LeftButton")
            eq(n.db.hud.shown, not shown)
            obj.OnClick({}, "RightButton")
            eq(e.HIVEFarmWindow:IsShown(), true)
        end
    end)

    test("The data bar works with the minimap button and the HUD hidden", function()
        local stub, objects = bar({})
        local e, n = boot({ globals = { LibStub = stub } })
        n.db.minimap.show = false
        n.MinimapButton.Refresh()
        n.HUD.SetShown(false)
        n.Tracker.StartSession()
        e.state.now = e.state.now + 1800
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 30 Gold.")
        tick(e, 1800)
        eq(objects["HIVE Farm"].text, "30g" .. n.L.GPH_SUFFIX)
    end)

    test("Without a data bar, or with a broken one, the addon starts all the same", function()
        for _, stub in ipairs({ false, function() return nil end, function() error("broken") end,
            function() return { NewDataObject = function() error("broken") end } end,
            function() return { NewDataObject = function() return nil end } end }) do
            local e, n = boot({ globals = { LibStub = stub or nil } })
            n.Tracker.StartSession()
            tick(e, 60)
            assert(e.HIVEFarmMinimapButton, "the rest is there")
        end
    end)
end
