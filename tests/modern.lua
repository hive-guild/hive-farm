return function(test, eq, boot, stub, addonDir)
    local function link(id, suffix)
        return ("|cnIQ2:|Hitem:%d::::::%s::60:::::::|h[Boots]|h|r"):format(id, suffix or "")
    end
    local function metadata(e, id, quality, class)
        e.state.items[id] = { id = id, name = "Boots", link = link(id), quality = quality or 1,
            sellPrice = 100, classID = class or 7, icon = 132535, bindType = 2 }
    end

    local function flushTimers(e)
        local i = 1
        while i <= #e.state.timers do
            local t = e.state.timers[i]
            if t.delay == 0 and not t.done then t.done = true; t.cb() end
            i = i + 1
        end
    end

    test("Drop alerts distinguish price sources and keep the total visible through a mixed queue", function()
        for _, locale in ipairs({ "enUS", "deDE", "koKR" }) do
            local e, n = boot({ locale = locale })
            local sounds = {}
            e.PlaySoundFile = function(path, channel)
                sounds[#sounds + 1] = { path, channel }
            end
            local function item(source, name)
                n.HUD.ShowDropAlert({ name = name or "Stone", quality = 3, source = source,
                    qty = 4, totalValue = 531200, icon = 132535 })
            end
            item("ATR", string.rep("x", 64))
            local t = e.HIVEFarmDropToast
            local glow = t.stateLine._reflection
            eq(t.val:GetText(), "53g 12s")
            eq(t.detail:GetText(), "×4 · " .. n.L.DROP_AUCTION .. " · " .. n.L.SRC_AUCTIONATOR)
            eq(t.name._font[2], 15)
            assert(t:GetWidth() <= 484)
            local now = t.since
            n.Emit("FONTS_CHANGED")
            eq(t.since, now)
            eq(t.anim:IsPlaying(), true)
            local left = t.name._points[1][4] + 56
            assert(left + t.name:GetWidth() + 16 + t.val:GetStringWidth() <= t:GetWidth())
            n.Emit("LOCKOUT_SLOT_FREED", 4, 5)
            item("EST-DE")
            item("CUSTOM")
            item("VND")
            eq(#sounds, 0, "play the slot sound when it appears")
            eq(#e.state.sounds, 1)
            t.anim:Finish()
            eq(t.name:GetText(), "5/5")
            eq(t.val:GetText(), "4/5")
            eq(t:GetHeight(), 32)
            assert(t:GetWidth() < 160)
            eq(t.name._font[2], 16)
            eq(t.val._font[2], 16)
            eq(t.name:GetFont(), t.val:GetFont())
            local leftPoint, rightPoint = t.name._points[1], t.val._points[1]
            eq(leftPoint[2], t.arrow)
            eq(rightPoint[2], t.arrow)
            eq(leftPoint[4], -rightPoint[4])
            eq(leftPoint[5], rightPoint[5])
            eq(t.arrow._points[1][2], t)
            eq(t.arrow._points[1][5], 0)
            eq(t.detail:IsShown(), false)
            eq(t.icon._farmGlyph, "dungeon")
            eq(t.iconBox:IsShown(), false)
            eq(t.arrow:IsShown(), true)
            eq(t.stateLine:IsShown(), false)
            eq(t:IsMouseClickEnabled(), false)
            n.Emit("FONTS_CHANGED")
            eq(#sounds, 1)
            eq(sounds[1][1], "Interface\\AddOns\\HIVEFarm\\Media\\Sounds\\SlotReady.ogg")
            eq(sounds[1][2], "SFX")
            eq(#e.state.sounds, 1, "no coin sound for a slot")
            for _, value in ipairs({ n.L.DROP_MATERIALS, n.L.RULE_MODE_CUSTOM, n.L.RULE_MODE_VENDOR }) do
                t.anim:Finish()
                eq(t:GetHeight(), 66)
                eq(t.iconBox:IsShown(), true)
                eq(t.arrow:IsShown(), false)
                eq(t.stateLine:IsShown(), true)
                eq(t.icon, t.itemIcon)
                eq(t.name:GetText(), "Stone")
                eq(t.itemIcon.keyline:IsShown(), true)
                eq(t.detail:IsShown(), true)
                eq(t.detail:GetText(), "×4 · " .. value)
                eq(t.stateLine._reflection, glow)
            end
            t.anim:Finish()
            eq(t:IsShown(), false)
            eq(#sounds, 1)
            eq(#e.state.sounds, 4)
            for _, sound in ipairs(e.state.sounds) do eq(sound, e.SOUNDKIT.LOOT_WINDOW_COIN_SOUND) end
            eq(t.current, nil)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Alerts retire an interrupted entry exactly once and keep only the five most recent waiting", function()
        local e, n = boot()
        for i = 1, 25 do n.HUD.ShowDropAlert({ name = tostring(i) }) end
        local t = e.HIVEFarmDropToast
        eq(t.name:GetText(), "1")
        t:Hide()
        local retry = e.state.timers[#e.state.timers]
        eq(retry.delay, 0.5)
        retry.cb()
        for i = 21, 25 do
            eq(t.name:GetText(), tostring(i))
            t.anim:Finish()
        end
        eq(t:IsShown(), false)
        n.HUD.ShowDropAlert({ name = "timeout" })
        e.state.now = e.state.now + 7
        n.HUD.ShowDropAlert({ name = "next" })
        eq(t.name:GetText(), "next")
        eq(t.anim:IsPlaying(), true)
        eq(next(n.Diagnostics), nil)
    end)

    test("A fallback timer cannot dismiss the next drop in the same frame", function()
        local e, n = boot()
        local create = e.CreateFrame
        e.CreateFrame = function(kind, name, ...)
            local frame = create(kind, name, ...)
            if name == "HIVEFarmDropToast" then frame.CreateAnimationGroup = nil end
            return frame
        end
        n.HUD.ShowDropAlert({ name = "first" })
        local t = e.HIVEFarmDropToast
        local old = e.state.timers[#e.state.timers]
        eq(old.delay, 4.2)
        t:Hide()
        n.HUD.ShowDropAlert({ name = "second" })
        old.cb()
        eq(t:IsShown(), true)
        eq(t.name:GetText(), "second")
        e.state.timers[#e.state.timers].cb()
        eq(t:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("Hidden HUD defers both layouts and reuses them after their first combat switch", function()
        local e, n = boot()
        eq(n.HUD.View.compact, nil)
        eq(e.HIVEFarmDropToast, nil)
        n.HUD.SetMode("micro")
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        n.HUD.SetShown(true)
        eq(n.HUD.View.compact, nil)
        n.HUD.SwapMode()
        eq(#n.HUD.View.compact.lootRows, 0)
        local built = #e.state.frames
        for _ = 1, 100 do n.HUD.SwapMode() end
        eq(#e.state.frames, built)
        eq(n.HUD.View.compact.gphBlock:IsMouseClickEnabled(), false)
        eq(n.HUD.View.compact.gphBlock:IsMouseMotionEnabled(), true)
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(n.HUD.View.compact.gphBlock:IsMouseClickEnabled(), true)
    end)

    test("Five marks stay under the count during an estimate and disappear on refusal", function()
        local e, n = boot()
        local view, c = n.HUD.View, n.UI.COLOR
        for _, micro in ipairs({ false, true }) do
            local marks = view.makePips(e.UIParent, micro)
            local before = #e.state.frames
            eq(#marks, 5)
            for _, scale in ipairs({ 0.7, 0.85, 1, 1.15, 1.5 }) do
                e.UIParent:SetScale(768 / 1080 * scale)
                local function pixels(v) return v * scale end
                for _, used in ipairs({ 4, 5 }) do
                    view.updatePips(marks, used, false)
                    view.fitPips(marks)
                    local origin = used == 5 and (micro and -23 or 112) or (micro and 0 or 32)
                    for i, mark in ipairs(marks) do
                        local w, h = pixels(mark:GetWidth()), pixels(mark:GetHeight())
                        local x = pixels(mark._points[1][4] - origin)
                        for _, v in ipairs({ w, h / 2, x }) do assert(math.abs(v - math.floor(v + 0.5)) < 1e-6, "whole pixels at " .. scale) end
                        eq(mark:GetWidth(), marks[1]:GetWidth())
                        eq(#mark._points, 1, "refitting never piles up anchors " .. i)
                    end
                end
            end
            e.UIParent:SetScale(1)
            for _, used in ipairs({ 0, 1, 2, 3, 4, 5, 6, 0 }) do
                for _, bare in ipairs({ false, true }) do
                    view.updatePips(marks, used, bare)
                    for i, mark in ipairs(marks) do
                        eq(mark:IsShown(), true)
                        eq(mark.edge:IsShown(), bare)
                        local ink = used >= 5 and c.emberRim or used == 4 and c.amber or c.gold
                        local color = i <= used and ink or (bare and c.text2 or c.edge2)
                        for j = 1, 3 do eq(mark._color[j], color[j]) end
                        eq(mark._color[4], bare and i > used and 0.65 or 1)
                    end
                    local last = marks[1]._color
                    view.updatePips(marks, used, bare)
                    eq(marks[1]._color, last)
                    if used == 5 then
                        view.updatePips(marks, used, bare, true)
                        for _, mark in ipairs(marks) do
                            eq(mark:IsShown(), false)
                            eq(mark.edge:IsShown(), false)
                        end
                    end
                end
            end
            eq(#e.state.frames, before)
        end
    end)

    test("Floating controls keep one fitted contour through icon, item and visibility changes", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        local tile, cfg = n.HUD.View.compact, n.db.hud
        eq(tile.playBtn.ico._farmShade, nil)
        eq(tile.icon._farmShade, nil)
        e.state.bags[0] = { slots = 3, items = {}, bagType = 0 }
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.RefreshBagSpace()
        cfg.frameless, cfg.locked = true, true
        n.HUD.Refresh()
        local shade = tile.playBtn.ico._farmShade
        local start = shade._texCoord[1]
        eq(shade:GetTexture(), n.Media.CONTOUR)
        eq(tile.bagIco._farmShade:IsShown(), true)
        eq(tile.lockIco._farmShade:IsShown(), true)
        n.Tracker.StartSession()
        n.HUD.Refresh()
        eq(tile.playBtn.ico._farmShade, shade)
        assert(shade._texCoord[1] ~= start)
        e.state.bags[0].slots = 18
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.Tracker.RefreshBagSpace()
        cfg.locked = false
        n.HUD.Refresh()
        eq(tile.bagIco._farmShade:IsShown(), false)
        eq(tile.lockIco._farmShade:IsShown(), false)
        local button = n.UI.ActionButton(e.UIParent, 120, 26, "plus", "test", "stone")
        button:SetFrameless(true)
        local contour = button.ico._farmShade
        button:SetItemAction(132535, "item")
        eq(contour:IsShown(), false)
        button:SetAction("play")
        eq(contour:IsShown(), true)
        eq(contour._texCoord[1], start)
        local children = #tile.playBtn._children
        for i = 1, 100 do
            cfg.frameless = i % 2 == 1
            n.HUD.Refresh()
            eq(shade:IsShown(), cfg.frameless)
            eq(tile.title._farmShade:IsShown(), cfg.frameless)
            eq(#tile.playBtn._children, children)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("Compact rates make room at the first timed tick and regain their full size after New", function()
        local e, n = boot({ locale = "enUS" })
        n.HUD.SetShown(true)
        local tile = n.HUD.View.compact
        local function digits(fs) return #fs:GetText() * fs._farmSz * 0.6 end
        tile.gph.GetUnboundedStringWidth, tile.totalVal.GetUnboundedStringWidth = digits, digits
        local t = n.Tracker
        metadata(e, 4338)
        t.StartSession()
        t.SetItemRule("item:4338:0", 4338, "custom", 9999999999, false, link(4338))
        t.AddLootedItem(link(4338), 4338, 20)
        n.HUD.Refresh()
        eq(tile.gph._farmSz, 28)
        eq(tile.totalVal:IsShown(), false)
        e.state.now = e.state.now + 60
        n.HUD.Refresh(true, e.state.now)
        eq(tile.totalVal:IsShown(), true)
        assert(tile.gph._farmSz < 28 and tile.totalVal._farmSz >= 12)
        assert(digits(tile.gph) + digits(tile.totalVal) + tile.gphUnit:GetStringWidth() <= 250)
        n.db.hud.frameless = true
        n.HUD.Refresh()
        eq(tile.gph._farmFlags, tile.gph._farmSz >= 20 and "OUTLINE" or "")
        eq(tile.totalVal._farmFlags, "")
        t.NewSession()
        n.HUD.Refresh()
        eq(tile.gph._farmSz, 28)
        eq(tile.totalVal._farmSz, 18)
        eq(tile.gph._farmFlags, "OUTLINE")
        eq(next(n.Diagnostics), nil)
    end)

    test("Run pace follows the route clock and hover feedback respects combat and frameless mode", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        local tile = n.HUD.View.compact
        eq(tile.pace, nil)
        local now = e.state.now
        n.db.run = { key = "209", name = "Zul'Farrak", instanceID = 209, elapsed = 0, resumedAt = now - 100, hadActivity = true }
        n.db.bestRuns = { ["209"] = { key = "209", bestSec = 200, count = 4, totalSec = 800 } }
        n.HUD.Refresh()
        eq(tile.pace:GetWidth(), math.floor(tile._paceWidth / 2 + 0.5))
        eq(tile.pace.track:GetWidth(), tile._paceWidth)
        eq(tile.pace.track:IsShown(), true)
        eq(tile.runBlock:GetHeight(), 48)
        eq(tile.runPb._points[1][5], 9)
        eq(tile.runDelta._points[1][5], -10)
        assert(tile._paceX > tile.runTime:GetStringWidth())
        assert(tile._paceX + tile._paceWidth + tile.runDelta:GetStringWidth() <= tile.runBlock:GetWidth() - 43)
        eq(tile.pace.tint, n.UI.COLOR.ok)
        n.HUD.Refresh(true, now + 110)
        eq(tile.pace:GetWidth(), tile._paceWidth)
        eq(tile.pace.tint, n.UI.COLOR.amber)
        local target = tile.runBlock
        target._scripts.OnEnter(target)
        eq(target.light:IsShown(), true)
        n.db.hud.bgAlpha = 0.2
        n.HUD.Refresh()
        eq(target.light:IsShown(), false)
        n.db.hud.bgAlpha = 0.9
        target._scripts.OnEnter(target)
        eq(target.light:IsShown(), true)
        n.db.hud.clickThroughCombat = false -- legacy saved false must still pass clicks in combat
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(target.light:IsShown(), false)
        target._scripts.OnEnter(target)
        eq(target.light:IsShown(), false)
        target._scripts.OnLeave(target)
        n.db.hud.frameless = true
        n.HUD.Refresh()
        eq(tile.pace:IsShown(), true)
        eq(tile.pace.track:IsShown(), true)
        eq(tile.runPbIco._farmShade:IsShown(), true)
        n.db.bestRuns = {}
        n.HUD.Refresh()
        eq(tile.runPbIco._farmShade:IsShown(), false)
        eq(tile.runBlock:GetHeight(), 30)
        eq(tile.runDelta._points[1][5], -1)
        n.db.hud.frameless, n.db.bestRuns = false, {}
        n.HUD.Refresh()
        eq(tile.pace:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("Full dungeon names stay in the tooltip when the live comparison needs a short name", function()
        local e, n = boot({ locale = "deDE" })
        n.HUD.SetShown(true)
        local tile = n.HUD.View.compact
        local name = "Der Tempel von Atal'Hakkar"
        n.db.run = { key = "109", name = name, instanceID = 109, elapsed = 0, resumedAt = e.state.now - 200, hadActivity = true }
        n.HUD.Refresh()
        eq(tile.runZone:GetText(), name)
        n.db.bestRuns = { ["109"] = { key = "109", bestSec = 700, count = 4, totalSec = 2800 } }
        n.HUD.Refresh()
        eq(tile.runZone:GetText(), "Versunkener Tempel")
        eq(n.db.run.name, name)
        tile.runBlock._scripts.OnEnter(tile.runBlock)
        assert(e.GameTooltip.lines[1]:find(name, 1, true))
        tile.runBlock._scripts.OnLeave(tile.runBlock)
        tile.runZone.GetUnboundedStringWidth = function() return 100 end
        n.Emit("FONTS_CHANGED")
        eq(tile.runZone:GetText(), name)
        eq(next(n.Diagnostics), nil)
    end)

    local function frames(e)
        return function(field, title)
            for _, f in ipairs(e.state.frames) do
                if f[field] and f:IsVisible() and (not title or f[field]:GetText() == title) then return f end
            end
            error("missing " .. field)
        end
    end

    test("The micro reference fits spare room and yields to bags, goals and long clocks", function()
        local e, n = boot()
        local s = e.state
        s.bags[0] = { slots = 12, bagType = 0, items = {} }
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.HUD.SetShown(true)
        n.HUD.SetMode("micro")
        n.db.run = { key = "209", name = "Zul'Farrak", elapsed = 0, resumedAt = s.now - 100, hadActivity = true }
        n.HUD.Refresh()
        local bar = frames(e)("runFs")
        local width, height, hit = bar:GetWidth(), bar:GetHeight(), bar.runHit:GetWidth()
        eq(bar.runPb, nil)
        n.db.bestRuns = { ["209"] = { key = "209", bestSec = 200, count = 4, totalSec = 800 } }
        n.HUD.Refresh()
        eq(bar.runPb:GetText(), n.FormatDuration(200))
        eq(bar.runPbIco:IsVisible(), true)
        eq(bar:GetWidth(), width)
        eq(bar:GetHeight(), height)
        assert(bar.runHit:GetWidth() >= hit + bar.runPb:GetStringWidth() + 24)
        n.db.hud.frameless = true
        n.HUD.Refresh()
        eq(bar.runPbIco._farmShade:IsVisible(), true)
        eq(bar.runPb._shadow[1], 1)
        s.bags[0].slots = 2
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.HUD.Refresh()
        eq(bar.runPb:IsVisible(), false)
        eq(bar.runPbIco._farmShade:IsVisible(), false)
        eq(bar.bagFs:IsVisible(), true)
        eq(bar.runHit:GetWidth(), hit)
        s.bags[0].slots = 12
        e.FireEvent("BAG_UPDATE_DELAYED")
        n.db.hud.frameless, n.db.hud.lockoutDisplay = false, "off"
        n.SetGoldGoal(100)
        n.HUD.Refresh()
        eq(bar:GetHeight(), height)
        eq(bar.runPb:IsVisible(), true)
        eq(bar.runPb._shadow[1], 0)
        assert(bar.goalTrack:GetWidth() >= 56)
        local measure = bar.runPb.GetUnboundedStringWidth
        bar.runPb.GetUnboundedStringWidth = function() return 172 end
        n.Emit("FONTS_CHANGED")
        eq(bar.runPb:IsVisible(), false)
        eq(bar:GetHeight(), height)
        eq(bar.runHit:GetWidth(), hit)
        bar.runPb.GetUnboundedStringWidth = measure
        n.Emit("FONTS_CHANGED")
        eq(bar.runPb:IsVisible(), true)
        n.db.run.missedActivity = true
        n.HUD.Refresh(true, s.now + 1)
        eq(bar.runPbIco:IsVisible(), false)
        eq(bar.runPb:IsVisible(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("Loot bursts keep the run, visits and goal steady until their inputs change", function()
        local e, n = boot()
        local s = e.state
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        s.inInstance, s.instanceType, s.instanceID, s.instanceName = true, "party", 209, "Zul'Farrak"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        s.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        s.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        n.db.bestRuns = { ["209"] = { key = "209", bestSec = 200, count = 4, totalSec = 800 } }
        n.SetGoldGoal(1)
        n.Window.Show("session")
        local tile, page = n.HUD.View.compact, frames(e)("slotRows")
        metadata(e, 14110)
        local function drop()
            n.Tracker.AddLootedItem(link(14110), 14110, 1)
            flushTimers(e)
        end
        s.now = s.now + 100
        drop()
        eq(tile.runTime:GetText(), n.FormatDuration(100))
        eq(tile.runPb:GetText(), n.FormatDuration(200))
        eq(page.slotRows[1].name:GetText(), "Zul'Farrak")
        local writes = 0
        local function observe(widget, method)
            local original = widget[method]
            widget[method] = function(self, ...)
                writes = writes + 1
                return original(self, ...)
            end
        end
        observe(tile.runZone, "SetPoint")
        observe(tile.runTime, "SetText")
        observe(tile.lockCountFs, "SetText")
        observe(tile.pips[1], "SetPoint")
        observe(page.slotRows[1].name, "SetText")
        observe(page.slotRows[1].timer, "SetText")
        observe(page.goalInput, "SetText")
        observe(tile.goalRow, "SetShown")
        observe(tile.runBlock, "SetShown")
        observe(tile.bagWarn, "SetShown")
        observe(tile.resetBtn, "SetShown")
        observe(page.lootSortBtn, "SetShown")
        for _ = 1, 9 do drop() end
        eq(n.Tracker.GetStats().itemCopper, 1000)
        eq(tile.goalPct:GetText():sub(1, 3), "10%")
        eq(writes, 0)
        s.now = s.now + 1
        drop()
        eq(tile.runTime:GetText(), n.FormatDuration(101))
        eq(tile.runDelta:GetText(), n.FormatDelta(-99))
        assert(writes > 0)
        n.db.lockouts[1].name = "Stratholme"
        n.db.bestRuns["209"].bestSec = 99
        n.db.hud.goldGoal = 2
        drop()
        eq(tile.runPb:GetText(), n.FormatDuration(99))
        eq(tile.runDelta:GetText(), n.FormatDelta(2))
        eq(page.slotRows[1].name:GetText(), "Stratholme")
        eq(page.goalInput:GetText(), "2")
        eq(page.resetBtn._disabled, true)
        eq(tile.resetBtn._disabled, true)
        n.db.run.resumedAt, n.db.run.elapsed = nil, 101
        drop()
        eq(tile.runTime._textColor[1], n.UI.COLOR.amber[1])
        eq(tile.pace.tint, n.UI.COLOR.text3)
        n.db.run.resumedAt = s.now
        n.db.hud.frameless = true
        drop()
        eq(tile.pace:IsShown(), true)
        eq(tile.runTime._shadow[1], 1)
        n.db.hud.frameless = false
        n.Emit("FONTS_CHANGED")
        eq(tile.pace:IsShown(), true)
        eq(tile.runTime._shadow[1], 0)
        writes = 0
        s.now = s.now + 1
        n.HUD.Refresh(true, s.now)
        eq(tile.runTime:GetText(), n.FormatDuration(102))
        eq(writes, 1)
        drop()
        eq(writes, 1)
        n.HUD.SetMode("micro")
        local bar = frames(e)("runFs")
        observe(bar.runFs, "SetText")
        observe(bar.lockCountFs, "SetText")
        observe(bar.pips[1], "SetPoint")
        observe(bar.pipBox, "SetWidth")
        observe(bar.pipBox, "SetPoint")
        observe(bar.pipBox, "SetShown")
        observe(bar.runHit, "SetShown")
        observe(bar.bagHit, "SetShown")
        writes = 0
        local base = bar.runHit:GetWidth()
        for _ = 1, 5 do drop() end
        eq(bar.runHit:GetWidth(), base)
        eq(writes, 0)
        s.now = s.now + 1
        drop()
        eq(bar.runFs:GetText(), n.FormatDuration(103))
        eq(writes, 1)
        n.db.hud.showResetBtn = false
        drop()
        eq(bar.resetBtn:IsShown(), false)
        eq(bar.pipBox._points[1][2], bar.row2)
        eq(bar.resetBtn._disabled, true)
        s.now = s.now + 3599
        drop()
        eq(bar.runFs:GetText(), n.FormatDuration(3702))
        n.db.run.name, n.db.run.key = "Stratholme", "329"
        drop()
        eq(bar.runPb:IsVisible(), false)
        eq(bar.runIco:GetTexture(), n.Media.ZoneIcon("Stratholme", "329"))
        eq(next(n.Diagnostics), nil)
    end)

    test("Price rows grow on demand, cancel a stale drag and reuse the visible slots", function()
        local e, n = boot()
        n.Window.Show("prices")
        local page = frames(e)("sections")
        local vendor = page.srcRows[1]
        eq(#page.srcRows, 1)
        eq(vendor._key, "vendor")
        eq(vendor.downBtn.border, nil)
        e.TSM_API = { GetCustomPriceValue = function() end }
        e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() end } } }
        n.Prices.InvalidateCache()
        n.Window.Refresh()
        eq(#page.srcRows, 3)
        local second = page.srcRows[2]
        second._scripts.OnDragStart(second)
        eq(second:GetAlpha(), 0.35)
        e.TSM_API = nil
        e.Auctionator = nil
        n.Prices.InvalidateCache()
        n.Window.Refresh()
        eq(page._scripts.OnUpdate, nil)
        eq(second:GetAlpha(), 1)
        eq(second:IsShown(), false)
        eq(second._key, nil)
        eq(page.srcRows[1]._key, "vendor")
        n.Window.ShowItemRules()
        local rules = page.rulesView
        eq(#rules.rows, 0)
        for _ = 1, 2 do
            assert(n.Prices.SetItemRule(2899, nil, "custom", 200, false, { name = "Test" }))
            eq(#rules.rows, 1)
            eq(rules.rows[1]._rule.id, 2899)
            n.Prices.ClearAllItemRules()
            eq(rules.rows[1]._rule, nil)
            eq(rules.rows[1]:IsShown(), false)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("Price rows pin vendor at the bottom and toggle auction sources cleanly", function()
        for _, locale in ipairs({ "enUS", "deDE", "koKR" }) do
            local e, n = boot({ locale = locale })
            metadata(e, 10003)
            e.TSM_API = { GetCustomPriceValue = function(src)
                if src ~= "DBRegionSaleRate" then return 1000 end
            end }
            n.Window.Show("prices")
            local p = frames(e)("sections")
            local first, last = p.srcRows[1], p.srcRows[2]
            local function price() return n.Prices.GetQuote(link(10003), 10003).value end
            eq(price(), 950)
            eq(p.tsmSeg:IsShown(), true)
            eq(p.vendorStop, nil)
            eq(first._key, "tsm")
            eq(last._key, "vendor")
            eq(last.upBtn:IsShown(), false)
            eq(last.grip:IsShown(), false)
            eq(last.onBtn:IsShown(), false)
            local source = n.db.prices.tsmSource
            last._scripts.OnEnter(last)
            eq(e.GameTooltip.lines[2], n.L.PRICE_VENDOR_FALLBACK)
            last._scripts.OnLeave(last)
            first._scripts.OnEnter(first)
            eq(e.GameTooltip.lines[2], n.L.PRICE_HINT)
            first._scripts.OnLeave(first)
            first.onBtn:Click()
            eq(n.db.prices.enabled.tsm, false)
            eq(p.tsmSeg:IsShown(), false)
            eq(price(), 100)
            first.onBtn:Click()
            eq(n.db.prices.enabled.tsm, true)
            eq(p.tsmSeg:IsShown(), true)
            eq(price(), 950)
            eq(n.db.prices.tsmSource, source)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A loaded source cannot inherit a held switch or displace the destination of an arrow", function()
        for _, control in ipairs({ "onBtn", "downBtn", "neighbor" }) do
            local e, n = boot()
            local tsm = { GetCustomPriceValue = function() end }
            local auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() end } } }
            if control == "neighbor" then e.TSM_API = tsm else e.Auctionator = auctionator end
            n.Prices.InvalidateCache()
            n.Window.Show("prices")
            local p = frames(e)("sections")
            local row = p.srcRows[1]
            local btn = control == "onBtn" and row.onBtn or row.downBtn
            local original = table.concat(n.db.prices.priority)
            if btn._scripts.OnMouseDown then btn._scripts.OnMouseDown(btn, "LeftButton") end
            if control == "neighbor" then
                e.Auctionator = auctionator
                e.FireEvent("ADDON_LOADED", "Auctionator")
            else
                e.TSM_API = tsm
                e.FireEvent("ADDON_LOADED", "TradeSkillMaster")
            end
            eq(row._key, "tsm")
            eq(p.srcRows[2]._key, "auctionator")
            btn:Click()
            eq(table.concat(n.db.prices.priority), original)
            assert(n.db.prices.enabled.tsm ~= false)
            btn._scripts.OnMouseDown(btn, "LeftButton")
            n.Window.Refresh()
            btn:Click()
            if control == "onBtn" then eq(n.db.prices.enabled.tsm, false)
            else eq(p.srcRows[1]._key, "auctionator") end
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Price navigation cancels a drag and pages through cached rule rows", function()
        local e, n = boot()
        local find = frames(e)
        for i = 1, 20 do
            assert(n.Prices.SetItemRule(20000 + i, nil, "custom", i * 100, false,
                { name = ("Boots %02d"):format(i), quality = 1, icon = 132535 }))
        end
        e.TSM_API = { GetCustomPriceValue = function() end }
        e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() end } } }
        n.Prices.InvalidateCache()
        n.Window.Show("prices")
        local page = find("sections")
        local src = page.srcRows[1]
        src._scripts.OnDragStart(src)
        assert(page._scripts.OnUpdate)
        page.sections.buttons[2]:Click()
        eq(page._scripts.OnUpdate, nil)
        local rules = page.rulesView
        local calls, list = 0, n.Prices.ListItemRules
        n.Prices.ListItemRules = function() calls = calls + 1; return list() end
        local pager, row = rules.pager, rules.rows[1]
        pager.up:Click()
        eq(pager.offset, 0)
        pager.down:Click()
        eq(rules.range:GetText(), n.L.LOOT_RANGE_FMT:format(10, 18, 20))
        pager.down:Click()
        pager.down:Click()
        eq(rules.range:GetText(), n.L.LOOT_RANGE_FMT:format(12, 20, 20))
        row._scripts.OnEnter(row)
        local before = e.GameTooltip.lines[1]
        row._parent._scripts.OnMouseWheel(row._parent, 1)
        eq(pager.offset, 10)
        assert(before ~= e.GameTooltip.lines[1])
        eq(e.GameTooltip.lines[1], row._rule.name)
        eq(calls, 0)
        n.Window.Show("session")
        n.Window.ShowItemRules()
        eq(calls, 1, "opening a detail should build its list only once")
        n.Prices.ClearAllItemRules()
        eq(rules.count, 0)
        eq(pager.up:IsShown(), false)
        eq(e.GameTooltip:IsOwned(row), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("Held run clicks cannot share, exclude, inspect or clear a replacement record", function()
        local e, n = boot()
        local history = {}
        for i = 1, 8 do
            history[i] = { key = tostring(i), name = "Dungeon " .. i, duration = 180, bestSec = 170 }
        end
        local changed
        n.Tracker.GetRunHistory = function() return history end
        n.Tracker.GetBestRuns = function() return history end
        n.Tracker.ToggleRunSkipped = function(r) changed = r end
        n.Tracker.ShareSummary = function(_, _, r) changed = r end
        n.Tracker.ClearBestRun = function(_, r) changed = r end
        n.Window.ShowRoutes = function(r) changed = r end
        n.Window.Show("session")
        local page = frames(e)("pbRows")
        local row = page.pbRows[1]
        for _, action in ipairs({ "exclude", "share", "inspect", "best", "clear" }) do
            changed = nil
            page.SetRunsView((action == "best" or action == "clear") and "best" or "recent")
            e.state.shiftDown = action == "share"
            local target = action == "clear" and row.del or row
            local button = action == "inspect" and "RightButton" or "LeftButton"
            target._scripts.OnMouseDown(target, button)
            page.runPager.down:Click()
            eq(row._best or row._recent, history[4])
            target:Click(button)
            eq(changed, nil, action)
            target._scripts.OnMouseDown(target, button)
            n.Window.Refresh()
            target:Click(button)
            if action == "clear" then
                eq(changed, nil, "the release over a replacement must not arm its confirmation")
                target:Click(button)
            end
            eq(changed, history[4], action)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("Run and route pages clamp, refresh hovered records and preserve the selected spot filter", function()
        local e, n = boot()
        local find = frames(e)
        local history, routes = {}, {}
        for i = 1, 8 do
            history[i] = { key = tostring(i), name = "Dungeon " .. i, duration = 180, bestSec = 170 }
            routes[i] = { n = 1, bosses = i }
        end
        for _, i in ipairs({ 1, 8 }) do
            routes[i] = { n = 3, bosses = i, sec = 300, safe = 100, est = 0, copper = 100, star = "",
                active = 1000 * i, cap = 500 * i, samples = {} }
        end
        n.Tracker.GetRunHistory = function() return history end
        n.Tracker.GetBestRuns = function() return history end
        n.RouteValues.Rows = function() return routes end
        n.Window.Show("session")
        local session = find("pbRows")
        local row, pager = session.pbRows[1], session.runPager
        pager.down:Click("RightButton")
        eq(session.pbRows[3]._recent, history[8])
        pager.up:Click("RightButton")
        eq(row._recent, history[1])
        pager.down:Click()
        eq(row._recent, history[4])
        row._scripts.OnEnter(row)
        row._parent._scripts.OnMouseWheel(row._parent, -1)
        assert(e.GameTooltip.lines[1]:find(history[5].name, 1, true))
        row:Click("RightButton")
        local stats = find("colHeads")
        local panel = stats.routes
        eq(panel.key, "5")
        eq(panel.rows[1].fields.active.rate:GetWidth(), 13)
        eq(panel.active.sub:GetText(), n.RouteValues.Label(routes[8]), "peak includes later pages")
        panel.pager.down:Click()
        panel.pager.down:Click()
        eq(panel.rows[5].data, routes[8])
        eq(panel.rows[5].fields.cap.rate:GetWidth(), 54)
        eq(panel.rows[1].fields.active.rate:IsShown(), false)
        routes[8].active, routes[8].cap = 12000000000000, 1000000000000
        n.Window.Refresh()
        local high = panel.rows[5].fields
        eq(high.active:GetWidth(), 118)
        eq(high.active.track:GetWidth(), 67)
        eq(high.active.rate:GetWidth(), 67)
        eq(high.cap.track:GetWidth(), 67)
        panel.pager.up:Click()
        eq(panel.rows[1].fields.active.track:GetWidth(), 67)
        panel.pager.down:Click()
        routes[8].active, routes[8].cap = 8000, 4000
        n.Window.Refresh()
        eq(high.active.track:GetWidth(), 107)
        local first = panel.rows[1]
        first._scripts.OnEnter(first)
        panel._scripts.OnMouseWheel(panel, 1)
        eq(first.data, routes[3])
        assert(e.GameTooltip.lines[1]:find(n.RouteValues.Label(routes[3]), 1, true))
        eq(panel.back.label:GetText(), n.L.NAV_SESSION)
        panel.back:Click()
        assert(n.Window.SessionVisible())
        eq(session.runPager.offset, 4)
        eq(row._recent, history[5])
        n.Window.Show("stats")
        eq(panel:IsVisible(), false)
        stats.SetView("inst")
        stats.SetView("log")
        find("fs", n.L.TAB_STATS):Click()
        eq(stats.filterSeg:IsVisible(), true)
        eq(stats.empty:GetText(), n.L.STATS_EMPTY_INST)
        n.Window.Show("session")
        session.SetRunsView("best")
        eq(pager.offset, 0)
        pager.down:Click()
        pager.down:Click()
        eq(row._best, history[6])
        row:Click()
        eq(panel.key, "6")
        eq(panel.rows[1].data, routes[1])
        eq(next(n.Diagnostics), nil)
    end)

    test("Empty stats show a calm surface across filters and hide the prompt on the first spot", function()
        for _, locale in ipairs({ "enUS", "deDE", "koKR" }) do
            local e, n = boot({ locale = locale })
            n.Window.Show("stats")
            local stats
            for _, f in ipairs(e.state.frames) do if f.colHeads then stats = f end end
            eq(stats.emptyArt, nil)
            eq(stats.clearBtn:IsShown(), false)
            eq(stats.empty:GetText(), n.L.STATS_EMPTY)
            stats.SetView("log")
            eq(stats.empty:GetText(), n.L.SESSIONS_EMPTY)
            stats.SetView("inst")
            eq(stats.empty:GetText(), n.L.STATS_EMPTY_INST)
            stats.SetView("all")
            eq(stats.empty:GetText(), n.L.STATS_EMPTY)
            n.Tracker.StartSession()
            e.FireEvent("CHAT_MSG_MONEY", locale == "deDE" and "Ihr plündert 1 Gold."
                or locale == "koKR" and "획득: 1골드" or "You loot 1 Gold")
            n.Window.Refresh()
            eq(stats.empty:IsVisible(), false)
            eq(stats.clearBtn:IsShown(), true)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("HUD shortcuts preserve the goal editor, drag and combat click-through", function()
        local e, n = boot({ locale = "deDE" })
        local find = frames(e)
        n.HUD.SetShown(true)
        n.Tracker.StartSession()
        local s = e.state
        s.inInstance, s.instanceType, s.instanceID, s.instanceName = true, "party", 209, "Zul'Farrak"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
        local card = n.HUD.View.compact
        card.winBtn:Click("RightButton")
        assert(find("partToggles"))
        card.winBtn:Click()
        eq(e.HIVEFarmWindow:IsShown(), false)
        local rate = card.gphBlock
        rate._scripts.OnMouseDown(rate)
        rate._scripts.OnDragStart(rate)
        rate._scripts.OnDragStop(rate)
        rate:Click()
        eq(e.HIVEFarmWindow:IsShown(), false)
        rate._scripts.OnMouseDown(rate)
        rate:Click()
        assert(n.Window.SessionVisible())
        local current = find("pbRows").routeLink
        eq(current.label:GetText(), s.instanceName)
        current:Click()
        eq(find("colHeads").routes.key, "209")
        find("colHeads").SetView("log")
        card.runBlock:Click()
        local stats = find("colHeads")
        eq(stats.routes.back.label:GetText(), n.L.ROUTE_BACK)
        eq(stats.routes.key, "209")
        eq(stats.routes:IsVisible(), true)
        find("fs", n.L.TAB_STATS):Click()
        eq(stats.routes:IsVisible(), false)
        n.Window.ShowItemRules()
        local prices = find("sections")
        assert(prices.rulesView:IsVisible())
        find("fs", n.L.TAB_PRICES):Click()
        assert(prices.settingsView:IsVisible())
        n.HUD.SetMode("micro")
        local micro = find("gphHit")
        micro.gphHit:Click("RightButton")
        assert(n.Window.SessionVisible())
        micro.gphHit:Click()
        assert(micro.goalEdit:IsShown())
        s.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(micro.goalEdit:IsShown(), false)
        micro.winBtn:Click("RightButton")
        assert(find("partToggles"))
        micro.gphHit:Click("RightButton")
        micro.runHit:Click()
        eq(n.Window.SessionVisible(), false)
        assert(find("partToggles"))
        eq(#s.secureClicks, 0)
        eq(next(n.Diagnostics), nil)
    end)

    test("Session columns keep large stack and run amounts intact and return space after repricing", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n = boot({ locale = locale })
            local t = n.Tracker
            n.SetGoldGoal(100)
            n.Window.Show("session")
            local page = frames(e)("lootBox")
            eq(page.chest, nil)
            eq(page.lootEmpty:IsShown(), true)
            local rate = page.kpis[1]
            local rows = page.lootRows
            eq(#rows, 0)
            local function measure(fs) return #fs:GetText() * fs._farmSz * 0.62 end
            rate.val.GetUnboundedStringWidth = measure
            local history = { key = "209", name = "Zul'Farrak", measured = true, copper = 199999999980,
                confirmed = 0, at = e.state.now, duration = 720 }
            n.db.runHistory = { history, { key = "209", name = "Zul'Farrak", copper = 10000, at = e.state.now - 800, duration = 700 } }
            local latest = page.pbRows[1]
            latest.gold.GetUnboundedStringWidth = measure
            metadata(e, 4338)
            metadata(e, 4339)
            t.StartSession()
            t.AddLootedItem(link(4339), 4339, 12345)
            flushTimers(e)
            eq(#rows, 1)
            rows[1].val.GetUnboundedStringWidth = measure
            t.SetItemRule("item:4338:0", 4338, "custom", 9999999999, false, link(4338))
            t.AddLootedItem(link(4338), 4338, 20)
            flushTimers(e)
            eq(#rows, 2)
            n.Window.Refresh()
            eq(page.lootEmpty:IsShown(), false)
            eq(rate.unit:GetText(), "")
            eq(rows[1].val:GetText(), n.FormatGold(history.copper, true))
            assert(rows[1].val:GetWidth() >= measure(rows[1].val))
            eq(rows[2].val:GetWidth(), rows[1].val:GetWidth())
            eq(rows[2].qty:GetText(), "×12345")
            assert(rows[2].qty:GetWidth() >= rows[2].qty:GetStringWidth())
            local room = rows[1].name:GetWidth()
            assert(latest.gold:GetWidth() >= measure(latest.gold))
            eq(page.pbRows[2].gold:GetWidth(), latest.gold:GetWidth())
            eq(rate.sub:GetText(), n.L.KPI_GOAL_SUB:format(n.FormatGoal(100), ">999"))
            e.state.now = e.state.now + 60
            n.Window.Refresh(true, e.state.now)
            assert(rate.unit:GetText():find(n.L.GPH_SUFFIX, 1, true))
            assert(rate.val._farmSz >= 12 and rate.val._farmSz < 26)
            assert(measure(rate.val) + rate.unit:GetStringWidth() <= rate:GetWidth() - 24)
            local short = rate.val._farmSz
            rate.val.GetUnboundedStringWidth = function(fs) return measure(fs) * 0.8 end
            n.Emit("FONTS_CHANGED")
            assert(rate.val._farmSz > short)
            history.copper, history.confirmed = 30000, 30000
            t.SetItemRule("item:4338:0", 4338, "custom", 100000, false, link(4338))
            n.Window.Refresh()
            eq(rate.val._farmSz, 26)
            eq(rows[1].val:GetWidth(), 72)
            eq(latest.gold:GetWidth(), 72)
            assert(rows[1].name:GetWidth() > room)
            t.NewSession()
            n.Window.Refresh()
            eq(page.lootEmpty:IsShown(), true)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("First live rate widens the entire table for a maximum price stack and leaves Close clear", function()
        for _, locale in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n = boot({ locale = locale })
            local t = n.Tracker
            metadata(e, 4338)
            t.StartSession()
            t.SetItemRule("item:4338:0", 4338, "custom", 9999999999, false, link(4338))
            t.AddLootedItem(link(4338), 4338, 20)
            e.state.now = e.state.now + 59
            n.Window.Show("stats")
            local p, pill = frames(e)("colHeads"), e.HIVEFarmWindow.statusPill
            local row = p.rows[1]
            local function measure(fs)
                return #fs:GetText():gsub("[\128-\191]", "") * fs._farmSz * 0.53
            end
            pill.fs.GetUnboundedStringWidth = measure
            row.gph.GetUnboundedStringWidth = measure
            eq(row.gph:GetWidth(), 90)
            eq(row.gph:GetText(), "--")
            e.state.now = e.state.now + 1
            n.Window.Refresh(true, e.state.now)
            local rate = n.FormatGPH(9999999999 * 20 * 60) .. n.L.GPH_UNIT_SHORT
            eq(row.gph:GetText(), rate)
            eq(row.gph:GetWidth(), 118)
            assert(measure(row.gph) <= row.gph:GetWidth())
            eq(row.barBg:GetWidth(), 86)
            assert(pill.fs:GetText():find(rate .. "*", 1, true))
            assert(measure(pill.fs) + 26 <= pill:GetWidth() and pill:GetWidth() <= 152)
            p.spotBasis:Click()
            eq(row.gph:GetWidth(), 90)
            eq(row.barBg:GetWidth(), 114)
            p.spotBasis:Click()
            eq(row.gph:GetWidth(), 118)
            t.ResetSession(false)
            p.SetView("log")
            eq(row.gph:GetText(), rate .. "*")
            eq(row.gph:GetWidth(), 118)
            assert(measure(row.gph) <= row.gph:GetWidth())
            assert(row.typical:GetWidth() >= 70)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Session loot follows changed and displaced rows under both orders and across page boundaries", function()
        local e, n = boot()
        local t = n.Tracker
        n.db.hud.dropAlert = false -- the first large stack builds the independent toast
        t.StartSession()
        n.Window.Show("session")
        local page = frames(e)("lootBox")
        local first, last = 30001, 30025
        for id = first, last do
            metadata(e, id)
            e.state.items[id].name = "Stack " .. id
            t.AddLootedItem(link(id), id, id - first + 1)
        end
        flushTimers(e)
        local slots = #e.state.frames
        for round = 1, 200 do
            if round % 25 == 0 then page.lootSortBtn:Click() end
            if round % 7 == 0 then page.lootBox._scripts.OnMouseWheel(page.lootBox, round % 3 == 0 and 1 or -1) end
            local id = first + (round * 13) % (last - first + 1)
            if round % 13 == 0 then
                t.SetItemRule("item:" .. id .. ":0", id, "custom", round * 726, false, link(id))
            else
                t.AddLootedItem(link(id), id, round % 9 + 1)
                flushTimers(e)
            end
            local items = page.lootSortBtn.latest and t.GetLatestItems() or t.GetSortedItems()
            local offset = page.pager.offset
            for i, row in ipairs(page.lootRows) do
                local it = items[offset + i]
                eq(row._entry, it)
                eq(row.name:GetText(), it.name)
                eq(row.val:GetText(), n.FormatGold(it.totalValue, true))
                eq(row.qty:IsShown(), it.count > 1)
                if it.count > 1 then eq(row.qty:GetText(), "×" .. it.count) end
            end
        end
        eq(#e.state.frames, slots)
        eq(next(n.Diagnostics), nil)
    end)

    test("Scrolled session loot keeps unchanged stacks under the pointer in both orders", function()
        for _, latest in ipairs({ false, true }) do
            local e, n = boot()
            local t = n.Tracker
            t.StartSession()
            n.Window.Show("session")
            local page = frames(e)("lootBox")
            for id = 10001, 10030 do
                metadata(e, id)
                e.state.items[id].sellPrice = id - 10000
                t.AddLootedItem(link(id), id, 1)
            end
            flushTimers(e)
            if latest then page.lootSortBtn:Click() end
            page.pager.down:Click()
            local first, held = page.lootRows[1]._entry, page.lootRows[2]._entry
            eq(first.id, 10020)
            eq(held.id, 10019)
            metadata(e, 10031)
            t.AddLootedItem(link(10031), 10031, 1)
            flushTimers(e)
            eq(page.lootRows[1]._entry, first, "incoming stack above the page")
            eq(page.pager.offset, 11)
            t.AddLootedItem(link(first.id), first.id, 5)
            flushTimers(e)
            eq(page.lootRows[2]._entry, held, "first row itself moved")
            t.RemoveItem(first.key)
            eq(page.lootRows[2]._entry, held, "removal above the page")
            page.lootBox._scripts.OnMouseWheel(page.lootBox, -1)
            eq(page.lootRows[1]._entry, held, "wheel still moves one row")
            page.pager.up:Click("RightButton")
            t.AddLootedItem(link(10031), 10031, 3)
            flushTimers(e)
            eq(page.pager.offset, 0)
            eq(page.lootRows[1]._entry.id, 10031)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Loot pagination clamps both ends and survives wheel steps, list shrink and New", function()
        local e, n = boot()
        n.Tracker.StartSession()
        n.Window.Show("session")
        local page
        for _, frame in ipairs(e.state.frames) do if frame.lootBox then page = frame end end
        eq(page.pager, nil)
        for id = 10001, 10023 do
            metadata(e, id)
            n.Tracker.AddLootedItem(link(id), id, 1)
        end
        flushTimers(e)
        local items = n.Tracker.GetSortedItems()
        eq(#page.lootRows, 10)
        local fullPaint = page.Refresh
        page.Refresh = function() error("paging should not repaint session actions") end
        local arrow, tip, L = page.pager.down, e.GameTooltip, n.L
        arrow._scripts.OnEnter(arrow)
        eq(tip.lines[1], L.NAV_NEXT .. " " .. L.LOOT_RANGE_FMT:format(11, 20, 23))
        eq(tip.lines[2], L.TIP_KEY_RCLICK .. " " .. L.NAV_LAST)
        arrow:Click("RightButton")
        eq(page.lootRows[10]._entry, items[23])
        eq(tip:IsOwned(arrow), false)
        arrow._scripts.OnLeave(arrow)
        local up = page.pager.up
        up._scripts.OnEnter(up)
        eq(tip.lines[2], L.TIP_KEY_RCLICK .. " " .. L.NAV_FIRST)
        up:Click("RightButton")
        eq(page.lootRows[1]._entry, items[1])
        eq(tip:IsOwned(up), false)
        up._scripts.OnLeave(up)
        arrow._scripts.OnEnter(arrow)
        page.pager.down:Click()
        eq(page.lootRows[1]._entry, items[11])
        eq(tip.lines[1], L.NAV_NEXT .. " " .. L.LOOT_RANGE_FMT:format(14, 23, 23))
        eq(tip.lines[2], nil, "both clicks reach the same destination")
        arrow._scripts.OnLeave(arrow)
        page.pager.down:Click()
        page.pager.down:Click()
        eq(page.lootRows[10]._entry, items[23])
        local row = page.lootRows[1]
        row._scripts.OnEnter(row)
        page.lootBox._scripts.OnMouseWheel(page.lootBox, 1)
        eq(page.lootRows[10]._entry, items[22])
        eq(e.GameTooltip:IsOwned(row), true)
        row._scripts.OnLeave(row)
        page.pager.up:Click()
        eq(page.lootRows[1]._entry, items[3])
        page.Refresh = fullPaint
        for i = 23, 11, -1 do n.Tracker.RemoveItem(items[i].key) end
        eq(page.pager.up:IsShown(), false)
        eq(page.lootRows[1]._entry, n.Tracker.GetSortedItems()[1])
        n.Tracker.ResetSession(true)
        eq(page.lootRows[1]._entry, nil)
        eq(next(n.Diagnostics), nil)
    end)

    test("Late material prices share one bag scan and preserve the disenchant queue", function()
        local e, n = boot({ locale = "enUS", enchanter = true })
        local s, t = e.state, n.Tracker
        n.Tour.Dismiss(true)
        local quotes, reads = 0, 0
        e.Auctionator = { API = { v1 = {
            GetDisenchantPriceByItemLink = function() return 25000 end,
            GetAuctionPriceByItemLink = function() quotes = quotes + 1; return 3000 end,
        } } }
        local bag = { slots = 20, bagType = 0, items = {} }
        s.bags[0] = bag
        t.StartSession()
        local first = #s.timers + 1
        local limit = first + 200
        local function paint()
            while first <= #s.timers do
                assert(first < limit, "unexpected retry loop")
                local timer = s.timers[first]
                first = first + 1
                if timer.delay == 0 then timer.cb() end
            end
        end
        for i = 1, 20 do
            local id = 30000 + i
            local item = ("|cnIQ%d:|Hitem:%d::::::::60:::::::|h[Drop %d]|h|r"):format(i <= 10 and 2 or 1, id, i)
            if i <= 10 then
                s.items[id] = { id = id, name = "Boots", link = item, quality = 2, itemLevel = 60,
                    icon = 132535, sellPrice = 8000, bindType = 2, classID = 4 }
            end
            bag.items[i] = { itemID = id, stackCount = 1, hyperlink = item, isBound = false }
            e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF:format(item))
        end
        e.FireEvent("BAG_UPDATE", 0)
        e.FireEvent("BAG_UPDATE_DELAYED")
        paint()
        eq(#n.Disenchant.GetQueue(), 10)
        eq(t.GetStats().pendingCount, 10)
        local get = e.C_Container.GetContainerItemInfo
        e.C_Container.GetContainerItemInfo = function(...)
            reads = reads + 1
            return get(...)
        end
        quotes = 0
        for i = 11, 20 do
            local id = 30000 + i
            s.items[id] = { id = id, name = "Cloth", link = bag.items[i].hyperlink,
                quality = 1, sellPrice = 100, classID = 7, bindType = 0 }
            e.FireEvent("ITEM_DATA_LOAD_RESULT", id, true)
            e.FireEvent("GET_ITEM_INFO_RECEIVED", id, true)
        end
        paint()
        local offered = {}
        for _, entry in ipairs(n.Disenchant.GetQueue()) do offered[entry.id] = entry.slot end
        eq(#n.Disenchant.GetQueue(), 10)
        for i = 1, 10 do eq(offered[30000 + i], i) end
        eq(t.GetStats().pendingCount, 0)
        eq(t.GetStats().gross, 108500)
        assert(quotes <= 20 and reads <= 20, "repeated scans for the same bag")
    end)

    test("Incremental loot positions agree with fresh sorts through ties, moves and removals", function()
        local _, n = boot()
        local state, t = n.TrackerState, n.Tracker
        local items = n.db.session.items
        local function verify(old, rebuilt)
            local pos = t.ItemPositions(rebuilt)
            eq(#old, #rebuilt)
            for i, entry in ipairs(old) do
                eq(entry, rebuilt[i])
                eq(pos[entry], i)
            end
        end
        for batch = 1, 40 do
            local value, latest = t.GetSortedItems(), t.GetLatestItems()
            for j = 1, 50 do
                local index = 50 * (batch - 1) + j
                local key = tostring(index * 47 % 151)
                local row = items[key] or { key = key }
                items[key] = row
                row.totalValue = index * 19 % 23
                row.lastAt, row.lastSerial = index % 5, index % 13
                row.count = index % 7 == 0 and 0 or 1
                state.rowChanged(row)
                for _, list in ipairs({ value, latest }) do
                    local at = t.ItemPositions(list)[row]
                    if row.count == 0 then eq(at, nil) else eq(list[at], row) end
                end
            end
            state.clearLists()
            verify(value, t.GetSortedItems())
            verify(latest, t.GetLatestItems())
        end
    end)

    test("A late position reader catches up with every shift and keeps a live map through removals", function()
        local _, n = boot()
        local state, t = n.TrackerState, n.Tracker
        local items = n.db.session.items
        local lists = { t.GetSortedItems(), t.GetLatestItems() }
        local indexes = {}
        local function check(list, pos)
            for i, row in ipairs(list) do eq(pos[row], i) end
            for _, row in pairs(items) do
                if row.count == 0 then eq(pos[row], nil) else eq(list[pos[row]], row) end
            end
        end
        for i = 1, 2000 do
            local key = tostring(i * 137 % 241)
            local row = items[key] or { key = key }
            items[key] = row
            row.totalValue = i * 19 % 811
            row.lastAt, row.lastSerial = math.floor(i / 12), i
            row.count = i % 11 == 0 and 0 or 1
            state.rowChanged(row)
            if i == 800 or i == 1400 then
                local which = i == 800 and 1 or 2
                indexes[which] = t.ItemPositions(lists[which])
                check(lists[which], indexes[which])
            end
            if i % 101 == 0 then
                for j, index in ipairs(indexes) do check(lists[j], index) end
            end
        end
        state.clearLists()
        for i, list in ipairs({ t.GetSortedItems(), t.GetLatestItems() }) do
            eq(#lists[i], #list)
            for j, row in ipairs(list) do
                eq(lists[i][j], row)
                eq(indexes[i][row], j)
            end
            eq(t.ItemPositions(lists[i]), nil)
        end
        eq(next(n.Diagnostics), nil)
    end)

    test("A cold item cache after login still filters new copies at their known quality", function()
        local cloth = "|cffffffff|Hitem:4338::::::::60:::::::|h[Mageweave Cloth]|h|r"
        local data = { name = "Cloth", link = cloth, quality = 1, sellPrice = 250, bindType = 0, classID = 7 }
        for _, before in ipairs({ 2, 0 }) do
            for _, after in ipairs({ 2, 0 }) do
                local e, n = boot()
                n.db.prices.minQuality = before
                e.state.items[4338] = data
                n.Tracker.StartSession()
                e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(cloth, 3))
                e.FireEvent("PLAYER_LOGOUT")
                local client, farm = boot({ savedDB = n.db })
                farm.db.prices.minQuality = after
                client.FireEvent("CHAT_MSG_LOOT", client.LOOT_ITEM_SELF_MULTIPLE:format(cloth, 2))
                local count = (before == 0 and 3 or 0) + (after == 0 and 2 or 0)
                eq(farm.Tracker.GetStats().gross, 250 * count)
                client.state.items[4338] = data
                client.FireEvent("ITEM_DATA_LOAD_RESULT", 4338, true)
                client.FireEvent("GET_ITEM_INFO_RECEIVED", 4338, true)
                local row = farm.db.session.items["item:4338:0"]
                eq(row.count, count)
                eq(row.filteredCount or 0, 5 - count)
                eq(#farm.Tracker.GetSortedItems(), count == 0 and 0 or 1)
                eq(farm.Tracker.GetStats().gross, 250 * count)
                eq(farm.Tracker.GetStats().pendingCount, 0)
            end
        end
    end)

    test("Delayed quality filters retire only pending counts and publish once", function()
        local e, n = boot()
        local t = n.Tracker
        n.db.prices.minQuality = 2
        t.StartSession()
        for id = 10001, 10100 do
            t.AddLootedItem(link(id), id, 2)
            metadata(e, id, id % 2 == 0 and 2 or 1)
        end
        eq(n.db.session.pendingCount, 200)
        eq(#t.GetSortedItems(), 100)
        eq(#t.GetLatestItems(), 100)
        local updates, changes = 0, 0
        n.On("TRACKER_UPDATED", function() updates = updates + 1 end)
        n.On("SESSION_ITEMS_CHANGED", function() changes = changes + 1 end)
        n.TrackerState.recomputeItemTotal = function() error("unnecessary full pass") end
        t.RevalueAllItems(true)
        eq(n.db.session.pendingCount, 0)
        eq(n.db.session.itemCopper, 10000)
        eq(#n.db.session.recent, 50)
        eq(#t.GetSortedItems(), 50)
        eq(#t.GetLatestItems(), 50)
        eq(updates, 1)
        eq(changes, 1)
        local revision = n.Prices.PriceRevision()
        for id = 10001, 10100 do e.FireEvent("ITEM_DATA_LOAD_RESULT", id, true) end
        eq(n.Prices.PriceRevision(), revision)
    end)

    test("Removing pending loot leaves no live price listener after New", function()
        local e, n = boot()
        n.Tracker.StartSession()
        n.Tracker.AddLootedItem(link(10002), 10002, 1)
        n.Tracker.RemoveItem(n.Tracker.GetSortedItems()[1].key)
        n.Tracker.ResetSession(true)
        local revision = n.Prices.PriceRevision()
        metadata(e, 10002)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
        eq(n.Prices.PriceRevision(), revision)
        eq(n.db.session.itemCopper, 0)
    end)

    test("The exact-link cache is bounded per profession and released on New", function()
        local e, n = boot()
        metadata(e, 10002, 2, 4)
        n.Tracker.StartSession()
        local weak = setmetatable({}, { __mode = "v" })
        for i = 1, 1200 do
            weak[i] = assert(n.Prices.GetQuote(link(10002, i), 10002, false, nil, i % 2 == 0))
        end
        collectgarbage("collect")
        eq(weak[1], nil)
        eq(weak[2], nil)
        for i = 1199, 1200 do eq(weak[i], n.Prices.GetQuote(link(10002, i), 10002, false, nil, i % 2 == 0)) end
        n.Tracker.ResetSession(true)
        collectgarbage("collect")
        eq(next(weak), nil)
    end)

    test("A broken HUD cannot stop the clock, zone reconciliation, databar or auto-pause", function()
        local e, n = stub.LoadAddon(addonDir)
        e.pcall = pcall
        local create = e.CreateFrame
        e.CreateFrame = function(kind, name, ...)
            if name == "HIVEFarmHUD" then error("private payload") end
            return create(kind, name, ...)
        end
        e.FireEvent("ADDON_LOADED", "HIVEFarm")
        e.FireEvent("PLAYER_LOGIN")
        e.FireEvent("PLAYER_ENTERING_WORLD")
        eq(e.HIVEFarmHUD, nil)
        eq(n.Diagnostics.LOGIN_UI, 1)
        eq(#e.state.tickers, 1)
        n.Tracker.StartSession()
        local broker, zone = 0, 0
        local reconcile = n.Lockouts.ReconcileZone
        n.Lockouts.ReconcileZone = function(...) zone = zone + 1; return reconcile(...) end
        n.MinimapButton.RefreshBroker = function() broker = broker + 1 end
        e.state.now = e.state.now + 1
        e.state.tickers[1].cb()
        eq(zone, 1)
        eq(broker, 1)
        e.state.resting = true
        e.state.tickers[1].cb()
        eq(n.db.session.autoPauseReason, "resting")
        for i = 1, 200 do n.Guard("test", error, "private payload " .. i) end
        eq(n.Diagnostics.test, 99)
        for label, count in pairs(n.Diagnostics) do
            assert(label == "test" or label == "LOGIN_UI")
            eq(type(count), "number")
        end
    end)

    test("A failed HUD repaint cannot keep an expired lockout on the clock", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        e.pcall = pcall
        n.HUD.Refresh = function() error("private payload") end
        n.db.lockouts = { { time = e.state.now - 3599 } }
        n.db.entryDeniedUntil = e.state.now + 1
        for _ = 1, 5 do
            e.state.now = e.state.now + 1
            e.state.tickers[1].cb()
        end
        eq(#n.db.lockouts, 0)
        eq(n.db.entryDeniedUntil, nil)
        eq(n.Diagnostics.hud, 1, "the next tick is idle")
        eq(n.Diagnostics.clock, nil)
    end)

    test("The latest and value lists track ties, repeats, removals and new sessions independently", function()
        local e, n = boot()
        local t = n.Tracker
        n.db.hud.lootSort = "latest"
        t.StartSession()
        local sorted = t.GetSortedItems
        t.GetSortedItems = function() error("latest asked for value order") end
        for id = 10001, 10020 do metadata(e, id); t.AddLootedItem(link(id), id, id - 10000) end
        local latest = t.GetLatestItems()
        t.GetSortedItems = sorted
        local value = t.GetSortedItems()
        for i = 1, 10 do
            local id = 10000 + i
            t.AddLootedItem(link(id), id, 1)
            eq(t.GetLatestItems(), latest)
            eq(latest[1].id, id)
            eq(t.GetSortedItems(), value)
            eq(value[1].id, 10020)
        end
        t.RemoveItem(latest[1].key)
        eq(#t.GetSortedItems(), 19)
        eq(t.GetLatestItems()[1].id, 10009)
        n.HUD.SetShown(false)
        n.Window.Show("session")
        n.Window.Toggle()
        local weak = setmetatable({ n.db.session.items, n.db.session.recent, t.GetSortedItems(), t.GetLatestItems() }, { __mode = "v" })
        t.ResetSession(true)
        collectgarbage("collect")
        eq(next(weak), nil, "hidden views released the old lists")
        eq(#t.GetLatestItems(), 0)
        eq(#t.GetSortedItems(), 0)
    end)

    test("Item data resolves every character and suffix for one ID and leaves unrelated drops alone", function()
        local _, n = boot({ charName = "First" })
        n.Tracker.StartSession()
        n.Tracker.AddLootedItem(link(10002, -19), 10002, 1)
        local e, m = boot({ charName = "Second", savedDB = n.db })
        local t = m.Tracker
        t.AddLootedItem(link(10002, -19), 10002, 2)
        t.AddLootedItem(link(10002, -20), 10002, 3)
        t.AddLootedItem(link(10003), 10003, 1)
        eq(#t.GetLatestItems(), 4)
        local calls, count = 0, m.LootIdentity.LootedCount
        m.LootIdentity.LootedCount = function(entry)
            calls = calls + 1
            eq(entry.id, 10002)
            return count(entry)
        end
        metadata(e, 10002, 2, 4)
        t.OnItemDataLoaded(10002, true)
        t.OnItemDataLoaded(10002, true)
        eq(calls, 3)
        eq(m.db.session.pendingCount, 1)
        eq(m.db.session.itemCopper, 600)
        eq(t.GetLatestItems()[1].id, 10003)
        eq(t.GetSortedItems()[1].count, 3)
        m.LootIdentity.LootedCount = count
        m.db.prices.minQuality = 2
        metadata(e, 10003)
        t.OnItemDataLoaded(10003, true)
        eq(#t.GetLatestItems(), 3)
        eq(#t.GetSortedItems(), 3)
        eq(m.db.session.pendingCount, 0)
    end)

    test("A vendor click between cache fill and the item event keeps the quality check indexed", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        t.AddLootedItem(link(10002), 10002, 1)
        local entry = t.GetLatestItems()[1]
        metadata(e, 10002)
        t.ForceVendorItem(entry.key)
        e.FireEvent("GET_ITEM_INFO_RECEIVED", 10002, true)
        e.FireEvent("ITEM_DATA_LOAD_RESULT", 10002, true)
        eq(n.db.session.pendingCount, 0)
        eq(n.db.session.itemCopper, 100)
        eq(entry.pendingDropAlertQty, nil)
        eq(entry.pendingQualityCheck, nil)
    end)

    test("New releases interrupted loot clicks and menus without acting on the next session", function()
        local e, n = boot()
        n.HUD.SetShown(true)
        local t = n.Tracker
        t.StartSession()
        metadata(e, 10002)
        t.AddLootedItem(link(10002), 10002, 1)
        flushTimers(e)
        n.Window.Show("session")
        local page
        for _, f in ipairs(e.state.frames) do
            if f.lootRows and f.RequestNew then page = f end
        end
        local tile, row = n.HUD.View.compact.lootRows[1], page.lootRows[1]
        page:RequestNew()
        tile._scripts.OnMouseDown(tile, "RightButton")
        row._scripts.OnClick(row, "RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), true)
        row._scripts.OnMouseDown(row, "LeftButton")
        local weak = setmetatable({ n.db.session, n.db.session.items, row._entry }, { __mode = "v" })
        t.ResetSession(true)
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false)
        collectgarbage("collect")
        eq(next(weak), nil)
        t.AddLootedItem(link(10002), 10002, 1)
        flushTimers(e)
        row._scripts.OnClick(row, "LeftButton")
        eq(t.GetLatestItems()[1].forcedVendor, nil)
        tile._mouseOver = true
        tile._scripts.OnMouseUp(tile, "RightButton")
        eq(e.HIVEFarmItemPriceMenu:IsShown(), false)
    end)

    test("Coin bursts keep loot totals, update stats once and alert on net goals with the HUD hidden", function()
        local e, n = boot({ locale = "enUS" })
        local t, state = n.Tracker, n.TrackerState
        n.HUD.SetShown(false)
        n.SetGoldGoal(1)
        t.StartSession()
        for id = 10001, 10020 do
            metadata(e, id)
            t.AddLootedItem(link(id), id, 1)
        end
        n.db.session.repairCopper = 1000
        n.db.prices.deductRepairs = true
        n.Window.Show("stats")
        local splits, snapshots, fills = 0, 0, 0
        local split, summary, fill = state.splitValue, t.GetLifetimeStats, t.FillStats
        local last
        state.splitValue = function(...) splits = splits + 1; return split(...) end
        t.GetLifetimeStats = function(...) snapshots = snapshots + 1; last = summary(...); return last end
        t.FillStats = function(...) fills = fills + 1; return fill(...) end
        local first = #e.state.timers + 1
        for i = 1, 10 do
            e.FireEvent("CHAT_MSG_MONEY", "You loot 10 Silver")
            eq(n.db.session.rawCopper, i * 1000)
            eq(n.db.session.goalAlerted, i >= 9, "a repair keeps the goal below 1g for one more drop")
        end
        for i = first, #e.state.timers do
            local job = e.state.timers[i]
            if job.delay == 0 then job.cb() end
        end
        eq(snapshots, 1)
        eq(last.rawCopper, 10000)
        eq(last.total, 11000)
        eq(splits, 0, "coins leave the spot's 20 item subtotals untouched")
        eq(fills, 0, "no hidden HUD snapshot")
        n.Prices.SetItemRule(10001, nil, "custom", 200)
        eq(last.total, 11100, "price edits still refresh items immediately")
        eq(next(n.Diagnostics), nil)
    end)

    test("Coins update the visible session without revisiting items or repainting the same status", function()
        local e, n = boot({ locale = "enUS" })
        n.HUD.SetShown(false)
        n.Tracker.StartSession()
        metadata(e, 10002)
        n.Tracker.AddLootedItem(link(10002), 10002, 1)
        n.Window.Show("session")
        local page = frames(e)("slotRows")
        local reads, writes = 0, 0
        local sorted, set = n.Tracker.GetSortedItems, page.kpis[4].sub.SetText
        n.Tracker.GetSortedItems = function(...) reads = reads + 1; return sorted(...) end
        page.kpis[4].sub.SetText = function(...) writes = writes + 1; return set(...) end
        for i = 1, 10 do
            e.FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver")
            flushTimers(e)
            eq(page.kpis[3]:GetText(), i .. "s")
        end
        eq(reads, 0)
        eq(writes, 0)
        n.Tracker.AddLootedItem(link(10002), 10002, 1)
        flushTimers(e)
        eq(page.lootRows[1]._cCnt, 2)
        n.Tracker.TogglePause()
        eq(page.kpis[4].sub:GetText(), n.L.PAUSED)
        assert(reads > 0 and writes > 0)
        eq(next(n.Diagnostics), nil)
    end)

    test("Stats repaint once after a loot burst while the books change with each drop", function()
        local e, n = boot()
        n.Tracker.StartSession()
        metadata(e, 10002)
        n.Window.Show("stats")
        local calls, snapshot = 0, n.Tracker.GetLifetimeStats
        n.Tracker.GetLifetimeStats = function(...) calls = calls + 1; return snapshot(...) end
        local first = #e.state.timers + 1
        for i = 1, 10 do
            n.Tracker.AddLootedItem(link(10002), 10002, 1)
            eq(n.db.session.itemCopper, i * 100)
        end
        for i = first, #e.state.timers do
            local timer = e.state.timers[i]
            if timer.delay == 0 then timer.cb() end
        end
        eq(calls, 1)
        n.Emit("PRICES_UPDATED")
        eq(calls, 2)
    end)

    test("Stats paint late item prices and quality filters once per burst without delaying totals", function()
        local e, n = boot()
        local t, state = n.Tracker, e.state
        n.db.prices.minQuality = 2
        t.StartSession()
        for id = 10001, 10020 do t.AddLootedItem(link(id), id, 1) end
        n.Window.Show("stats")
        local snapshot, calls, seen = t.GetLifetimeStats, 0
        t.GetLifetimeStats = function(...)
            calls = calls + 1
            seen = snapshot(...)
            return seen
        end
        local nextJob = #state.timers + 1
        local function paint()
            while nextJob <= #state.timers do
                local job = state.timers[nextJob]
                nextJob = nextJob + 1
                if job.delay == 0 then job.cb() end
            end
        end
        local function resolve(i)
            local id = 10000 + i
            metadata(e, id, i % 2 == 0 and 2 or 1)
            e.FireEvent("ITEM_DATA_LOAD_RESULT", id, true)
            e.FireEvent("GET_ITEM_INFO_RECEIVED", id, true)
            eq(t.GetStats().pendingCount, 20 - i)
            eq(t.GetStats().itemCopper, math.floor(i / 2) * 100)
        end
        for i = 1, 16 do resolve(i) end
        eq(calls, 0)
        paint()
        eq(calls, 1)
        eq(seen.pendingCount, 4)
        eq(seen.total, 800)
        resolve(17)
        n.Window.Refresh()
        eq(calls, 2)
        eq(seen.pendingCount, 3)
        paint()
        eq(calls, 2, "a full refresh already included the price")
        resolve(18)
        n.Window.Show("session")
        local session
        for _, f in ipairs(state.frames) do if f.lootBox then session = f end end
        local visible, refresh = 0, session.Refresh
        session.Refresh = function(...) visible = visible + 1; return refresh(...) end
        paint()
        eq(visible, 0, "queued stats never repaint the next tab")
        eq(calls, 2)
        resolve(19)
        eq(visible, 0, "session rows coalesce itemData bursts to the next frame")
        paint()
        eq(visible, 1, "session rows refresh once on next frame")
        n.Window.Show("stats")
        eq(calls, 3)
        eq(seen.pendingCount, 1)
        resolve(20)
        n.Window.Toggle()
        paint()
        eq(calls, 3, "a closed tab does no work")
        n.Window.Show("stats")
        eq(seen.pendingCount, 0)
        eq(seen.total, 1000)
        eq(next(n.Diagnostics), nil)
    end)

    test("A stats clock can consume queued loot without losing a follow-up price in the same frame", function()
        local e, n = boot()
        local t = n.Tracker
        t.StartSession()
        n.Window.Show("stats")
        local nextJob, snapshots, seen = #e.state.timers + 1, 0
        local snapshot = t.GetLifetimeStats
        t.GetLifetimeStats = function(...)
            snapshots = snapshots + 1
            seen = snapshot(...)
            return seen
        end
        local function paint()
            while nextJob <= #e.state.timers do
                local job = e.state.timers[nextJob]
                nextJob = nextJob + 1
                if job.delay == 0 then job.cb() end
            end
        end
        t.AddLootedItem(link(10002), 10002, 2)
        n.Window.Refresh(true, e.state.now + 1)
        eq(snapshots, 1)
        eq(seen.pendingCount, 2)
        metadata(e, 10002)
        e.FireEvent("GET_ITEM_INFO_RECEIVED", 10002, true)
        t.AddLootedItem(link(10002), 10002, 1)
        paint()
        eq(snapshots, 2)
        eq(seen.pendingCount, 0)
        eq(seen.total, 300)
        t.AddLootedItem(link(10002), 10002, 1)
        n.Window.Toggle()
        n.Window.Show("stats")
        eq(snapshots, 3)
        eq(seen.total, 400)
        paint()
        eq(snapshots, 3)
        eq(next(n.Diagnostics), nil)
    end)

    test("BootyBayBroker honours readiness, callbacks, source, age, exact links and vendor priority", function()
        local ready, notify, owner, asked, age, source, price = false, nil, nil, {}, 10, "scan", 20000
        local api = {
            VERSION = 1,
            RegisterForPriceUpdate = function(name, fn) owner, notify = name, fn; return true end,
            PricesReady = function() return ready end,
            GetItemPrice = function(item)
                asked[#asked + 1] = item
                if item == link(10002, -19) then return price, source, age end
                if item == 10002 then return 999999, "scan", 5 end
            end,
        }
        local e, n = boot({ globals = { BootyBayBrokerAPI = api } })
        metadata(e, 10002, 2, 4)
        local p, item = n.Prices, link(10002, -19)
        eq(owner, "HIVEFarm")
        eq(p.IsInstalled("bbb"), true)
        eq(p.IsAvailable("bbb"), false)
        n.Tracker.StartSession()
        n.Tracker.AddLootedItem(item, 10002, 1)
        eq(#asked, 0)
        ready = true
        notify()
        eq(n.db.session.itemCopper, 19000)
        eq(p.GetQuote(item, 10002).source, "BBB")
        source, age = "delivered", 2 * 86400
        notify()
        local q = p.GetQuote(item, 10002)
        eq(q.stale, true)
        eq(q.hasQuote, false)
        age = 1
        eq(p.GetQuote(item, 10002).source, "BBBData")
        eq(p.GetQuote(link(10002, -20), 10002).source, "VND")
        for _, v in ipairs(asked) do assert(v == item or v == link(10002, -20)) end
        ready = false
        eq(p.GetQuote(item, 10002).source, "VND")
        ready = true
        n.db.prices.priority = { "vendor", "bbb" }
        eq(p.GetQuote(item, 10002).source, "VND")
        local before, repaints = #asked, 0
        n.On("PRICES_UPDATED", function() repaints = repaints + 1 end)
        notify()
        n.db.prices.priority, n.db.prices.enabled.bbb = { "bbb", "vendor" }, false
        notify()
        eq(repaints, 0, "inactive broker prices cannot trigger a full session revaluation")
        for _ = 1, 10 do e.state.tickers[1].cb() end
        eq(#asked, before)
    end)

    test("Late broker locks refresh bag offers without replacing prices from another character", function()
        for _, mode in ipairs({ "disabled", "afterVendor", "loading" }) do
            local e, n = boot({ charName = "Farm" })
            metadata(e, 10002)
            e.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10000 end } } }
            n.Tracker.StartSession()
            n.Tracker.AddLootedItem(link(10002), 10002, 1)
            eq(n.db.session.itemCopper, 9500)
            if mode == "disabled" then n.db.prices.enabled.bbb = false end
            if mode == "afterVendor" then n.db.prices.priority = { "vendor", "bbb" } end
            e.FireEvent("PLAYER_LOGOUT")
            local f, m = boot({ savedDB = n.db, charName = "Bank" })
            metadata(f, 10002)
            local de, bags, notify = 0, 0, nil
            m.Disenchant.Scan = function() de = de + 1 end
            m.BagActions.ScanHudActions = function() bags = bags + 1 end
            f.BootyBayBrokerAPI = {
                VERSION = 1, IsPlayerLocked = function() return true end,
                PricesReady = function() return mode ~= "loading" end,
                GetItemPrice = function() return 5000, "scan", 0 end,
                RegisterForPriceUpdate = function(_, cb) notify = cb; return true end,
            }
            f.FireEvent("ADDON_LOADED", "BootyBayBroker")
            eq(m.db.session.itemCopper, 9500, mode)
            eq(m.BootyBay.Allows(0, 1), false)
            eq(de, 1)
            eq(bags, 1)
            if mode ~= "loading" then
                notify()
                eq(m.db.session.itemCopper, 9500, mode)
            end
        end
    end)

    test("Price-only and unregistered brokers are read on demand and never grant unknown locks", function()
        local e, n = boot()
        metadata(e, 10003)
        local p, item, price = n.Prices, link(10003), 1000
        local api = { VERSION = 1, GetItemPrice = function() return price, "scan", 0 end }
        e.BootyBayBrokerAPI = api
        e.FireEvent("ADDON_LOADED", "BootyBayBroker")
        eq(p.GetQuote(item, 10003).value, 950)
        eq(n.BootyBay.Allows(0, 1), false)
        api.RegisterForPriceUpdate = function() return false end
        n.BootyBay.Connect()
        price = 2000
        eq(p.GetQuote(item, 10003).value, 1900)
        local hidden = {}
        e.state.secretValues[hidden] = true
        for _, bad in ipairs({ function() error("offline") end, function() return hidden end, function() return nil end,
            function() return 0 end, function() return true end }) do
            api.IsPlayerLocked = bad
            eq(n.BootyBay.Allows(0, 1), false)
        end
        api.IsPlayerLocked = function() return false end
        eq(n.BootyBay.Allows(0, 1), true)
        for _, bad in ipairs({ function() error("offline") end, function() return hidden, "scan", 0 end,
            function() return 5000, hidden, 0 end, function() return 5000, "scan", hidden end,
            function() return 5000, "invalid", 0 end, function() return 5000, "scan", -1 end }) do
            api.GetItemPrice = bad
            eq(p.GetQuote(item, 10003).source, "VND")
        end
        api.VERSION = 2
        eq(n.BootyBay.Allows(0, 1), false)
        eq(p.IsAvailable("bbb"), false)
        e.BootyBayBrokerAPI = setmetatable({}, { __index = function() error("not ready") end })
        eq(n.BootyBay.Allows(0, 1), false)
        eq(p.GetQuote(item, 10003).source, "VND")
    end)
end
