return function(test, eq, boot, addonDir)
    local function setup(locale, saved)
        local e, n = boot({ locale = locale or "enUS", savedDB = saved, playerGUID = "Player-1" })
        local units, sounds = {}, {}
        local player = e.UnitName
        e.UnitName = function(unit)
            if unit == "player" then return player(unit) end
            return units[unit] and units[unit].name
        end
        e.UnitGUID = function(unit)
            if unit == "player" then return "Player-1" end
            return units[unit] and units[unit].id
        end
        e.UnitExists = function(u) return u == "player" or units[u] ~= nil end
        e.UnitClassification = function(u) return units[u] and units[u].rank or "normal" end
        e.UnitIsVisible = function(u) return not units[u].far end
        e.UnitIsPlayer = function(u) return units[u].player end
        e.UnitIsTapDenied = function(u) return units[u].taken end
        e.UnitIsDead = function(u) return units[u].dead end
        e.UnitCanAttack = function(_, u) return not units[u].friendly end
        e.SetPortraitTexture = function(tex, u)
            if not e.state.noFace then tex:SetTexture("face-" .. u) end
        end
        e.PlaySoundFile = function(path, channel) sounds[#sounds + 1] = { path, channel } end
        e.C_NamePlate = { GetNamePlateForUnit = function() return e.plate end }
        e.UIParent:SetSize(1600, 900)
        e.UIParent.GetCenter = function(self) return self:GetWidth() / 2, self:GetHeight() / 2 end
        return e, n, units, sounds
    end

    local function mob(id, name)
        return { id = "Creature-" .. id, name = name or "Sandarr Dunereaver", rank = "rareelite" }
    end

    local function spawn(e, units, id, name)
        units.nameplate2 = mob(id, name)
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        return e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
    end

    local function press(btn)
        btn._scripts.OnMouseDown(btn, "LeftButton")
        btn:Click()
    end

    local function position(frame, parent, x, y)
        local pt, rel, rp, dx, dy = frame:GetPoint()
        eq(pt, "CENTER")
        eq(rel, parent)
        eq(rp, "CENTER")
        eq(dx, x)
        eq(dy, y)
    end

    test("Rare and lockout notifications ship all seven sound files", function()
        local _, n = setup()
        local files = {}
        local function check(path)
            local relative = assert(path:match("^Interface\\AddOns\\HIVEFarm\\(.*)$")):gsub("\\", "/")
            local f = assert(io.open(addonDir .. "/" .. relative, "rb"))
            eq(f:read(4), "OggS")
            f:close()
            eq(files[relative], nil)
            files[relative] = true
        end
        check(n.Media.SLOT_SOUND)
        for _, name in ipairs({ "chime", "double", "tick" }) do
            check(n.Media.RARE_SOUNDS[name].soft)
            check(n.Media.RARE_SOUNDS[name].normal)
        end
    end)

    test("Rare alerts use a portrait, a single chime at normal volume and a separate full-size click target", function()
        for _, loc in ipairs({ "enUS", "deDE", "koKR" }) do
            local e, n, units, sounds = setup(loc)
            eq(e.HIVEFarmRareAlert, nil)
            e.state.inInstance, e.state.instanceType = true, "party"
            local card, btn = spawn(e, units, 1)
            position(card, e.UIParent, 0, 135)
            position(btn, e.UIParent, 0, 135)
            eq(btn:GetWidth(), card:GetWidth())
            eq(btn:GetHeight(), card:GetHeight())
            eq(btn:GetAttribute("useOnKeyDown"), false)
            eq(btn._protected, true)
            eq(card:IsMouseClickEnabled(), false)
            eq(card.face:GetTexture(), "face-nameplate2")
            eq(card.rank:GetText(), n.L.RARE_ELITE)
            eq(card.title:GetText(), units.nameplate2.name)
            eq(sounds[1][1], "Interface\\AddOns\\HIVEFarm\\Media\\Sounds\\Chime1Normal.ogg")
            eq(sounds[1][2], "SFX")
            local timers = #e.state.timers
            units.mouseover, units.party1target = units.nameplate2, units.nameplate2
            for _ = 1, 100 do
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                e.FireEvent("UNIT_TARGET", "party1")
                e.FireEvent("UNIT_CLASSIFICATION_CHANGED", "nameplate2")
            end
            eq(#sounds, 1)
            eq(#e.state.timers, timers)
            eq(#e.state.secureClicks, 0)
            press(btn)
            eq(e.state.secureClicks[1].macro, "/targetexact [nocombat] Sandarr Dunereaver")
            eq(card:IsShown(), true, "wait for target confirmation")
            units.target = units.nameplate2
            e.FireEvent("PLAYER_TARGET_CHANGED")
            eq(card:IsShown(), false)
            eq(btn:IsShown(), false)
            eq(e.state.stateDrivers[btn], nil)
            eq(#sounds, 1)
            units.target = nil
            n.Emit("INSTANCES_RESET")
            spawn(e, units, 1)
            eq(#sounds, 2)
            e.state.timers[timers].cb()
            eq(card:IsShown(), true, "an older timer cannot dismiss the next sighting")
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            eq(btn:GetAttribute("macrotext1"), nil)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Dragging a rare never targets it and the saved center survives shorter names, reload and resize", function()
        local e, n, units = setup()
        local f, b = spawn(e, units, 1)
        b._scripts.OnMouseDown(b)
        b._scripts.OnDragStart(b)
        f.GetCenter = function() return 400, 675 end
        b._scripts.OnDragStop(b)
        b:Click()
        eq(#e.state.secureClicks, 0)
        position(f, e.UIParent, -400, 225)
        position(b, e.UIParent, -400, 225)
        press(b)
        eq(#e.state.secureClicks, 1, "a fresh click still works")
        e.FireEvent("PLAYER_LEAVING_WORLD")
        local e2, n2, units2 = setup("deDE", n.db)
        e2.UIParent:SetSize(1920, 1080)
        local f2, b2 = spawn(e2, units2, 2, "Zerillis")
        position(f2, e2.UIParent, -480, 270)
        position(b2, e2.UIParent, -480, 270)
        n2.Rares.Preview(false)
        eq(f2:IsMouseClickEnabled(), true)
        eq(b2:IsShown(), false)
        f2._scripts.OnDragStart(f2)
        f2.GetCenter = function() return 1910, 200 end
        f2._scripts.OnDragStop(f2)
        eq(f2:IsShown(), true, "the preview stays available for another adjustment")
        spawn(e2, units2, 3, "Tunnelweb Matriarch")
        local _, _, _, x = f2:GetPoint()
        eq(x + f2:GetWidth() / 2, 960, "right edge stays visible")
        position(b2, e2.UIParent, x, -340)
        n2.Rares.Preview(true)
        position(f2, e2.UIParent, 0, 162)
        eq(n2.db.hud.rareX, nil)
        eq(n2.db.hud.rareY, nil)
        eq(next(n2.Diagnostics), nil)
    end)

    test("Rare alerts ignore ineligible units, PvP instances and protected values", function()
        local e, n, units, sounds = setup()
        local row = mob(1)
        units.nameplate2 = row
        for _, why in ipairs({ "far", "friendly", "player", "dead", "taken" }) do
            row[why] = true
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
            row[why] = nil
        end
        e.state.secretValues["sealed"] = true
        for _, bad in ipairs({ "normal", "elite", "worldboss", "sealed" }) do
            row.rank = bad
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        end
        row.rank = "rare"
        e.FireEvent("FORBIDDEN_NAME_PLATE_UNIT_ADDED", "nameplate2")
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "sealed")
        e.state.inInstance, e.state.instanceType = true, "pvp"
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        eq(e.HIVEFarmRareAlert, nil)
        e.state.inInstance = false
        row.name, row.id = "sealed", "sealed"
        e.FireEvent("UNIT_CLASSIFICATION_CHANGED", "nameplate2")
        eq(e.HIVEFarmRareAlert.title:GetText(), "sealed")
        eq(e.HIVEFarmRareAlert.rank:GetText(), n.L.RARE_RANK)
        eq(e.HIVEFarmRareTarget, nil, "a protected plate alone is not a target command")
        eq(e.HIVEFarmRareAlert:IsMouseClickEnabled(), true, "the notice can still be moved")
        row.name, row.id = "Thunderstomp", "Creature-2"
        e.FireEvent("UNIT_NAME_UPDATE", "nameplate2")
        eq(#sounds, 1)
        eq(e.HIVEFarmRareTarget:IsShown(), true)
        eq(e.HIVEFarmRareAlert.title:GetText(), "Thunderstomp")
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.now = e.state.now + 61
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare with a display-only name in Zul'Farrak is readable, movable and targetable from its plate", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        local f, b = spawn(e, units, 45, "Zerillis")
        eq(f.title:GetText(), "Zerillis")
        eq(f.rank:GetText(), "Rare Elite")
        eq(f:GetHeight(), 82)
        eq(f:GetWidth(), 224)
        eq(f.title:GetWidth(), 0, "native text width keeps the name centered")
        eq(f.face:GetWidth(), 48)
        eq(select(2, f.title:GetFont()), 24)
        eq(select(2, f.rank:GetFont()), 17)
        local command = "/targetexact [nocombat] "
        local expected = command .. table.concat({ "Sandarr Dunereaver", "Dustwraith", "Zerillis" }, "\n" .. command)
        eq(b:GetAttribute("macrotext1"), expected)
        eq(b:GetAttribute("type1"), "macro")
        eq(b:GetAttribute("unit"), nil)
        eq(b:GetWidth(), f:GetWidth())
        b._scripts.OnMouseDown(b)
        b._scripts.OnDragStart(b)
        f.GetCenter = function() return 600, 675 end
        b._scripts.OnDragStop(b)
        b:Click()
        eq(#e.state.secureClicks, 0)
        position(f, e.UIParent, -200, 225)
        position(b.anchor, e.UIParent, -200, 225)
        eq(select(2, b:GetPoint(1)), b.anchor.label)
        eq(select(2, b:GetPoint(2)), b.anchor.label)
        b._scripts.OnEnter(b)
        e.state.now = e.state.now + 11
        e.state.timers[#e.state.timers].cb()
        eq(f:IsShown(), true, "give the player time to click")
        press(b)
        eq(e.state.secureClicks[1].action, "macro")
        eq(e.state.secureClicks[1].macro, expected)
        eq(#sounds, 1)
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        eq(b:IsShown(), false)
        eq(b:GetAttribute("unit"), nil)
        eq(next(n.Diagnostics), nil)
    end)

    test("Long protected rare names keep both the portrait and click area on screen and respect hover", function()
        local e, n, units = setup("deDE")
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        local name = "Sandarr der Wüstenräuber"
        e.state.secretValues[name], e.state.secretValues["Creature-45"] = true, true
        n.db.hud.rareX = -0.5
        local f, b = spawn(e, units, 45, name)
        local _, _, _, x = f:GetPoint()
        assert(800 + x >= 216, "the portrait must stay on screen")
        position(b.anchor, e.UIParent, x, 135)
        n.db.hud.rareX = 0.5
        e.FireEvent("UI_SCALE_CHANGED")
        position(f, e.UIParent, -x, 135)
        position(b.anchor, e.UIParent, -x, 135)
        eq(f.title:GetWidth(), 0, "let the client position the ends of the text")
        f.IsMouseOver, b.IsMouseOver = function() error("restricted region") end, function() error("restricted button") end
        b._scripts.OnEnter(b)
        e.state.now = e.state.now + 10
        e.state.timers[#e.state.timers].cb()
        eq(b:IsShown(), true)
        b._scripts.OnLeave(b)
        e.state.now = e.state.now + 2
        e.state.timers[#e.state.timers].cb()
        eq(f:IsShown(), false)
        eq(b:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("An unclickable rare on a restricted plate expires without measuring it", function()
        local e, n, units = setup()
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        e.plate = { IsForbidden = function() return false end }
        local f = spawn(e, units, 45, "Zerillis")
        eq(select(2, f:GetPoint()), e.plate)
        f.IsMouseOver = function() error("restricted region") end
        e.state.now = e.state.now + 10
        e.state.timers[#e.state.timers].cb()
        eq(f:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare mouseover retains the original dungeon level when the pointer leaves for the click", function()
        local e, n, units = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 33
        e.state.secretValues.Gefell, e.state.secretValues["Creature-21"] = true, true
        local row = mob(21, "Gefell")
        units.mouseover = row
        e.UnitIsUnit = function(a, b) return units[a] == units[b] end
        e.UnitLevel = function(u) return units[u] and 21 or 0 end
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        units.mouseover = nil
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        local b = e.HIVEFarmRareTarget
        b._scripts.OnMouseDown(b)
        b._scripts.OnDragStart(b)
        e.HIVEFarmRareAlert.GetCenter = function() return 600, 675 end
        b._scripts.OnDragStop(b)
        eq(b.anchor.label:GetText(), "Gefell", "the button still covers the full label after dragging")
        e.FireEvent("UI_SCALE_CHANGED")
        eq(e.HIVEFarmRareAlert.title:GetText(), "Gefell")
        position(b.anchor, e.UIParent, -200, 225)
        b._scripts.OnEnter(b)
        press(b)
        eq(#e.state.secureClicks, 1)
        eq(e.state.secureClicks[1].macro:match("^(.-)\n"), "/targetexact [nocombat] Gefell")
        units.target = row
        e.FireEvent("PLAYER_TARGET_CHANGED")
        eq(b:IsShown(), false, "the mouseover ended, but the click selected the rare")
        e.plate = { IsForbidden = function() return false end }
        units.nameplate2 = row
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        eq(e.HIVEFarmRareMark:IsShown(), true)
        eq(e.HIVEFarmRareAlert:IsShown(), false)
        eq(b:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare accepts a drag before the client finishes loading the NPC name", function()
        local e, n, units, sounds = setup()
        units.nameplate2 = { rank = "rareelite" }
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
        eq(b, nil, "do not offer an empty targeting button")
        eq(f:IsMouseClickEnabled(), true)
        f._scripts.OnDragStart(f)
        f.GetCenter = function() return 1000, 675 end
        f._scripts.OnDragStop(f)
        units.nameplate2 = mob(45, "Zerillis")
        e.FireEvent("UNIT_NAME_UPDATE", "nameplate2")
        eq(f.title:GetText(), "Zerillis")
        eq(e.HIVEFarmRareTarget:GetAttribute("macrotext1"), "/targetexact [nocombat] Zerillis")
        position(f, e.UIParent, 200, 225)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare names for restricted dungeons use only localized exact targets, never auto-target", function()
        local instances = { 33, 34, 36, 43, 47, 90, 189, 209, 229, 230, 329, 349, 2959, 2970, 2974, 2999, 3001, 3039 }
        for loc, sandarr in pairs({ enUS = "Sandarr Dunereaver", deDE = "Sandarr der Wüstenräuber", koKR = "산다르 듄리버" }) do
            local e, n, units = setup(loc)
            local all = {}
            for _, id in ipairs(instances) do
                local found = false
                for level = 1, 63 do
                    local list = n.Instances.RareTargets(id, level)
                    if list then
                        found = true
                        local bytes = 0
                        for _, name in ipairs(list) do
                            assert(#name > 0 and not name:find("[%c%[%];|/]"), name)
                            if loc == "koKR" then assert(name:find("[\224-\239]"), name) end
                            all[name] = true
                            bytes = bytes + #("/targetexact [nocombat] " .. name .. "\n")
                        end
                        assert(bytes <= 255)
                    end
                end
                assert(found, id)
            end
            local count = 0
            for _ in pairs(all) do count = count + 1 end
            eq(count, 42)
            eq(n.Instances.RareTargets(229, 45), nil)
            eq(n.Instances.RareTargets(123456, 45), nil)
            eq(n.Instances.RareTargets(209, 45)[1], sandarr)
            eq(e.HIVEFarmRareAlert, nil)
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.secretValues[sandarr], e.state.secretValues["Creature-45"] = true, true
            local _, b = spawn(e, units, 45, sandarr)
            eq(#e.state.secureClicks, 0)
            press(b)
            local macro = e.state.secureClicks[1].macro
            eq(macro:match("^(.-)\n"), "/targetexact [nocombat] " .. sandarr)
            for line in macro:gmatch("[^\n]+") do assert(all[line:match("^/targetexact %[%w+%] (.+)$")]) end
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Rare alerts point to the correct bar when no safe name is known or two plates match", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues.Zerillis, e.state.secretValues.Dustwraith, e.state.secretValues["Creature-45"] = true, true, true
        local plates = {}
        for _, uid in ipairs({ "nameplate2", "nameplate4" }) do
            local p = e.CreateFrame("Frame", nil, e.UIParent)
            p.IsForbidden = function() return false end
            plates[uid] = p
        end
        e.C_NamePlate.GetNamePlateForUnit = function(u) return plates[u] end
        local f, b = spawn(e, units, 45, "Zerillis")
        eq(b:IsShown(), true)
        units.nameplate4 = mob(45, "Dustwraith")
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
        eq(select(2, f:GetPoint()), plates.nameplate4)
        eq(b:IsShown(), false)
        eq(f:IsMouseClickEnabled(), false)
        eq(#e.state.secureClicks, 0)
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        eq(b:IsShown(), true)
        eq(#sounds, 1)
        n.Emit("INSTANCES_RESET")
        e.state.instanceID = 99999
        spawn(e, units, 45, "Zerillis")
        eq(select(2, f:GetPoint()), plates.nameplate2)
        eq(b:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare name arriving on a later frame can be displayed without ever reading its length", function()
        local e, n, units, sounds = setup()
        units.nameplate2 = { rank = "rareelite" }
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        local f = e.HIVEFarmRareAlert
        local measured = 0
        f.title.GetStringWidth = function() measured = measured + 1; return 0 end
        f.title.GetUnboundedStringWidth = f.title.GetStringWidth
        units.nameplate2.name = "Zerillis"
        e.state.secretValues.Zerillis = true
        local retry = e.state.timers[#e.state.timers]
        retry.cb()
        eq(f.title:GetText(), "Zerillis")
        eq(f.rank:GetText(), "Rare Elite")
        eq(measured, 0)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare on a plate with protected identity is the same sighting on hover and on target", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        local f, b = spawn(e, units, 45, "Zerillis")
        e.plate = { IsForbidden = function() return false end, GetUnit = function() return "nameplate2" end }
        units.mouseover = units.nameplate2
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        eq(b:GetAttribute("unit"), nil)
        eq(b:GetAttribute("macrotext1"):match("Zerillis$"), "Zerillis")
        press(b)
        units.target = units.nameplate2
        e.FireEvent("PLAYER_TARGET_CHANGED")
        eq(#sounds, 1)
        eq(f:IsShown(), false)
        eq(b:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare clicks still work when one of two party members changes target", function()
        local e, n, units, sounds = setup()
        units.party1target = mob(1)
        units.party2target = units.party1target
        e.FireEvent("UNIT_TARGET", "party1")
        e.FireEvent("UNIT_TARGET", "party2")
        units.party1target = nil
        e.FireEvent("UNIT_TARGET", "party1")
        press(e.HIVEFarmRareTarget)
        eq(#e.state.secureClicks, 1)
        eq(e.state.secureClicks[1].macro, "/targetexact [nocombat] Sandarr Dunereaver")
        units.party2target = nil
        e.FireEvent("UNIT_TARGET", "party2")
        eq(e.HIVEFarmRareAlert:IsShown(), false, "do not offer an empty click")
        eq(e.HIVEFarmRareTarget:IsShown(), false)
        eq(#e.state.secureClicks, 1, "no stale target when the last source is gone")
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("A protected rare keeps a second party source until the last player changes targets", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues["Sandarr Dunereaver"], e.state.secretValues["Creature-45"] = true, true
        units.party1target = mob(45)
        units.party2target = units.party1target
        e.FireEvent("UNIT_TARGET", "party1")
        e.FireEvent("UNIT_TARGET", "party2")
        units.party1target = nil
        e.FireEvent("UNIT_TARGET", "party1")
        local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
        eq(f:IsShown(), true)
        eq(b:IsShown(), true)
        press(b)
        eq(#e.state.secureClicks, 1)
        units.party2target = nil
        e.FireEvent("UNIT_TARGET", "party2")
        eq(f:IsShown(), false)
        eq(b:IsShown(), false)
        e.state.now = e.state.now + 2
        spawn(e, units, 45)
        eq(b:IsShown(), true, "a late plate resumes the original sighting")
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("A protected rare returns to a live party or focus source after a brief plate", function()
        for _, source in ipairs({ "party1target", "focus" }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.secretValues["Sandarr Dunereaver"], e.state.secretValues["Creature-45"] = true, true
            local row = mob(45)
            units[source] = row
            if source == "focus" then
                e.FireEvent("PLAYER_FOCUS_CHANGED")
            else
                units.party2target = row
                e.FireEvent("UNIT_TARGET", "party1")
                e.FireEvent("UNIT_TARGET", "party2")
            end
            local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
            units.nameplate2 = row
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
            eq(f.face:GetTexture(), "face-nameplate2")
            e.state.now = e.state.now + 2
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            eq(f:IsShown(), true)
            eq(b:IsShown(), true)
            eq(f.face:GetTexture(), "face-" .. source)
            press(b)
            eq(#e.state.secureClicks, 1)
            -- The same handoff must also work while the player moves the alert.
            units.nameplate2 = row
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
            eq(f.face:GetTexture(), "face-nameplate2")
            b._scripts.OnMouseDown(b)
            b._scripts.OnDragStart(b)
            f.GetCenter = function() return 600, 675 end
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            eq(b:IsShown(), true, "keep the drag owner until the mouse is released")
            b._scripts.OnDragStop(b)
            b:Click()
            eq(#e.state.secureClicks, 1, "moving the alert must not target")
            position(b.anchor, e.UIParent, -200, 225)
            press(b)
            eq(#e.state.secureClicks, 2, "the next click still works")
            eq(#sounds, 1)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A protected rare selected from a party alert only leaves one portrait when the plate arrives", function()
        for _, canCompare in ipairs({ true, false }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.secretValues["Sandarr Dunereaver"], e.state.secretValues["Creature-45"] = true, true
            e.UnitIsUnit = function(a, b)
                if not canCompare and a == "party1target" then error("restricted") end
                return units[a] == units[b]
            end
            units.party1target = mob(45)
            e.FireEvent("UNIT_TARGET", "party1")
            local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
            press(b)
            units.target = units.party1target
            e.FireEvent("PLAYER_TARGET_CHANGED")
            eq(f:IsShown(), false, "confirmed without a plate")
            e.plate = { IsForbidden = function() return false end, GetUnit = function() return "nameplate2" end }
            units.nameplate2 = units.target
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
            eq(f:IsShown(), false)
            eq(b:IsShown(), false)
            eq(e.HIVEFarmRareMark:IsShown(), true)
            eq(#sounds, 1)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A confirmed rare click leaves the dragon on its bar until death, target change or plate removal", function()
        for _, reason in ipairs({ "death", "switch", "removed", "off", "portal" }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.instanceName = "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.secretValues["Sandarr Dunereaver"], e.state.secretValues["Creature-45"] = true, true
            e.plate = e.CreateFrame("Frame", nil, e.UIParent)
            e.plate.IsForbidden = function() return false end
            e.UnitIsUnit = function(a, b) return units[a] == units[b] end
            local f, b = spawn(e, units, 45)
            local timeout = e.state.timers[#e.state.timers]
            press(b)
            eq(e.HIVEFarmRareMark, nil, "wait for the target to change")
            units.target = units.nameplate2
            e.FireEvent("PLAYER_TARGET_CHANGED")
            local mark = e.HIVEFarmRareMark
            eq(f:IsShown(), false)
            eq(b:IsShown(), false)
            eq(mark:IsShown(), true)
            eq(mark:IsMouseClickEnabled(), false)
            eq(mark.face:GetTexture(), "face-nameplate2")
            eq(select(2, mark:GetPoint()), e.plate)
            e.state.combat = true
            e.FireEvent("PLAYER_REGEN_DISABLED")
            e.state.now = e.state.now + 12
            timeout.cb()
            e.FireEvent("UNIT_HEALTH", "target")
            eq(mark:IsShown(), true)
            if reason == "death" then
                units.target.dead = true
                e.FireEvent("UNIT_HEALTH", "target")
            elseif reason == "switch" then
                units.target = nil
                e.FireEvent("PLAYER_TARGET_CHANGED")
            elseif reason == "removed" then
                e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            elseif reason == "off" then
                n.Rares.SetEnabled(false)
            else
                e.FireEvent("PLAYER_LEAVING_WORLD")
            end
            eq(mark:IsShown(), false, reason)
            eq(mark._events.UNIT_HEALTH, nil)
            eq(#sounds, 1)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Rare markers leave both HIVE Combat card stacks free on either side and on top", function()
        for pos, points in pairs({
            right = { "LEFT", "RIGHT", "BOTTOMLEFT", "TOPLEFT" },
            left = { "RIGHT", "LEFT", "BOTTOMRIGHT", "TOPRIGHT" },
            top = { "TOPRIGHT", "BOTTOMRIGHT", "TOPRIGHT", "BOTTOMRIGHT" },
        }) do
            local e, n, units, sounds = setup()
            e.HIVECombatDB = { pos = pos }
            e.plate = e.CreateFrame("Frame", nil, e.UIParent)
            e.plate.IsForbidden = function() return false end
            e.state.combat = true
            local f = spawn(e, units, 55)
            local from, relative, to = f:GetPoint()
            eq(from, points[1])
            eq(relative, e.plate)
            eq(to, points[2])
            eq(f:GetFrameStrata(), "MEDIUM")
            units.target = units.nameplate2
            e.FireEvent("PLAYER_TARGET_CHANGED")
            local mark = e.HIVEFarmRareMark
            from, relative, to = mark:GetPoint()
            eq(from, points[3])
            eq(relative, e.plate)
            eq(to, points[4])
            eq(mark:GetFrameStrata(), "MEDIUM")
            eq(f:IsShown(), false)
            e.state.combat = false
            e.FireEvent("PLAYER_REGEN_ENABLED")
            units.nameplate4 = mob(46, "Dustwraith")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
            eq(f:IsShown(), true)
            eq(mark:IsShown(), true)
            eq(mark.unit, "nameplate2")
            eq(#sounds, 2)
            eq(e.HIVECombatDB.pos, pos)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A rare briefly visible in Zul'Farrak can still be clicked after it returns beyond the original timeout", function()
        for _, hidden in ipairs({ true, false }) do
            for _, source in ipairs({ "nameplate3", "mouseover", "party1target", "focus", "softenemy" }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.instanceName = "Zul'Farrak"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                e.UnitIsUnit = function(a, b) return units[a] == units[b] end
                local f, b = spawn(e, units, 45, "Zerillis")
                local row = units.nameplate2
                local first = e.state.timers[#e.state.timers]
                e.state.now = e.state.now + 0.25
                units.nameplate2 = nil
                e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
                eq(b:IsShown(), false, "no click without a valid source")
                e.state.now = e.state.now + 13
                first.cb()
                units[source] = row
                local events = { nameplate3 = "NAME_PLATE_UNIT_ADDED", mouseover = "UPDATE_MOUSEOVER_UNIT",
                    party1target = "UNIT_TARGET", focus = "PLAYER_FOCUS_CHANGED", softenemy = "PLAYER_SOFT_ENEMY_CHANGED" }
                e.FireEvent(events[source], source == "party1target" and "party1" or source)
                eq(f:IsShown(), true, "the rare is back via " .. source)
                eq(b:IsShown(), true)
                eq(#sounds, 1)
                eq(e.state.timers[#e.state.timers].delay, 9.75)
                e.state.now = e.state.now + 9
                press(b)
                eq(#e.state.secureClicks, 1)
                units.target = row
                e.FireEvent("PLAYER_TARGET_CHANGED")
                eq(f:IsShown(), false)
                eq(b:IsShown(), false)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A rare interrupted at a combat boundary stays quiet when identity becomes protected or readable", function()
        for _, hidden in ipairs({ true, false }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.instanceName = "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
            e.state.combat = hidden
            local f = spawn(e, units, 45, "Zerillis")
            e.state.now = e.state.now + 0.25
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            e.state.combat = not hidden
            e.FireEvent(hidden and "PLAYER_REGEN_ENABLED" or "PLAYER_REGEN_DISABLED")
            e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = not hidden, not hidden
            e.state.now = e.state.now + 13
            units.nameplate3 = mob(45, "Zerillis")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
            eq(f:IsShown(), true)
            eq(#sounds, 1)
            eq(e.state.timers[#e.state.timers].delay, 9.75)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A rare going out of sight during a click keeps its unused alert time", function()
        for _, hidden in ipairs({ true, false }) do
            for _, source in ipairs({ "focus", "party1target", "softenemy", "nameplate3" }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                local row = mob(45, "Zerillis")
                units[source] = row
                local events = { focus = "PLAYER_FOCUS_CHANGED", party1target = "UNIT_TARGET",
                    softenemy = "PLAYER_SOFT_ENEMY_CHANGED", nameplate3 = "NAME_PLATE_UNIT_ADDED" }
                e.FireEvent(events[source], source == "party1target" and "party1" or source)
                local b = e.HIVEFarmRareTarget
                b._scripts.OnMouseDown(b)
                e.state.now = e.state.now + 0.25
                row.far = true
                b:Click()
                eq(#e.state.secureClicks, 0)
                eq(b:IsShown(), false)
                e.state.now = e.state.now + 2
                row.far = false
                units.nameplate2 = row
                e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
                eq(b:IsShown(), true, "the failed click must not consume the sighting")
                eq(e.state.timers[#e.state.timers].delay, 9.75)
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A dead rare loses its click immediately even without a plate", function()
        for _, event in ipairs({ "UNIT_FLAGS", "UNIT_HEALTH", "click" }) do
            for _, source in ipairs({ "focus", "party1target", "softenemy", "mouseover" }) do
                for _, hidden in ipairs({ false, true }) do
                    local e, n, units, sounds = setup()
                    e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                    e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                    local f, b = spawn(e, units, 45, "Zerillis")
                    local row = units.nameplate2
                    units.nameplate2 = nil
                    e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
                    units[source] = row
                    e.FireEvent("UNIT_NAME_UPDATE", source)
                    eq(b:IsShown(), true)
                    row.dead = true
                    if event == "click" then press(b) else e.FireEvent(event, source) end
                    eq(b:IsShown(), false, source .. " " .. event)
                    eq(f:IsShown(), false)
                    eq(f._events.UNIT_HEALTH, nil)
                    eq(#e.state.secureClicks, 0)
                    eq(#sounds, 1)
                    eq(next(n.Diagnostics), nil)
                end
            end
        end
    end)

    test("A rare spotted by mouseover stays clickable when the cursor crosses another unit on its way", function()
        for _, scenario in ipairs({ "outdoor", "dungeon", "protected" }) do
            for _, crossing in ipairs({ "party", "player", "normal", "ground" }) do
                local e, n, units, sounds = setup()
                if scenario ~= "outdoor" then
                    e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                    e.state.instanceName = "Zul'Farrak"
                    e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                end
                local row = mob(45, "Zerillis")
                local hidden = scenario == "protected"
                e.state.secretValues.Zerillis, e.state.secretValues[row.id] = hidden, hidden
                units.mouseover = row
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
                local macro = b:GetAttribute("macrotext1")
                local first = #e.state.timers
                e.state.now = e.state.now + 0.25
                units.mouseover = crossing ~= "ground" and { name = crossing, id = crossing == "player" and "Player-1" or "Unit-2",
                    rank = "normal", player = crossing ~= "normal" } or nil
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                e.state.now = e.state.now + 0.25
                units.mouseover = nil
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                eq(b:IsShown(), true, scenario .. " crossing " .. crossing)
                b._scripts.OnEnter(b)
                e.state.now = e.state.now + 1
                for i = first + 1, #e.state.timers do e.state.timers[i].cb() end
                eq(b:IsShown(), true)
                eq(f.title:GetText(), "Zerillis")
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(e.state.secureClicks[1].macro, macro)
                units.target = row
                e.FireEvent("PLAYER_TARGET_CHANGED")
                eq(f:IsShown(), false)
                eq(b:IsShown(), false)
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A rare spotted only with the pointer gives the full ten seconds to reach the alert", function()
        for _, hidden in ipairs({ false, true }) do
            for _, crossing in ipairs({ "ground", "goblin" }) do
                for _, travel in ipairs({ 1.1, 5, 9 }) do
                    local e, n, units, sounds = setup()
                    if hidden then
                        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                        e.state.instanceName = "Zul'Farrak"
                        e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
                    end
                    local row = mob(45, "Zerillis")
                    units.mouseover = row
                    e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                    local b = e.HIVEFarmRareTarget
                    local macro = b:GetAttribute("macrotext1")
                    local first = #e.state.timers
                    e.state.now = e.state.now + 0.25
                    units.mouseover = crossing == "goblin" and { id = "Creature-46", name = "Goblin", rank = "normal" } or nil
                    e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                    e.state.now = e.state.now + travel
                    for i = first + 1, #e.state.timers do
                        local timer = e.state.timers[i]
                        if timer.scheduledAt + timer.delay <= e.state.now then timer.cb() end
                    end
                    units.mouseover = nil
                    e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                    eq(b:IsShown(), true, crossing .. " after " .. travel .. " seconds")
                    b._scripts.OnEnter(b)
                    press(b)
                    eq(#e.state.secureClicks, 1)
                    eq(e.state.secureClicks[1].macro, macro)
                    units.target = row
                    e.FireEvent("PLAYER_TARGET_CHANGED")
                    eq(b:IsShown(), false)
                    eq(#sounds, 1)
                    eq(next(n.Diagnostics), nil)
                end
            end
        end
    end)

    test("A different visible rare at the same level cannot unmute a completed readable name", function()
        for _, flags in ipairs({ { true, true }, { true, false }, { false, true } }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.secretValues["Creature-45"], e.state.secretValues["Creature-46"] = flags[1], true
            local f = spawn(e, units, 45, "Zerillis")
            e.state.now = e.state.now + 10
            e.state.timers[#e.state.timers].cb()
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            units.nameplate3 = mob(46, "Dustwraith")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
            e.state.now = e.state.now + 13
            e.state.timers[#e.state.timers].cb()
            e.state.secretValues["Creature-45"] = flags[2]
            spawn(e, units, 45, "Zerillis")
            eq(#sounds, 2)
            eq(f:IsShown(), false)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A delayed mouseover check cannot dismiss a rare that is back or a new alert", function()
        local e, n, units, sounds = setup()
        local f, b = spawn(e, units, 1)
        local rare = units.nameplate2
        units.mouseover = rare
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        local function cross()
            units.mouseover = { name = "Goblin", rank = "normal", id = "Creature-4" }
            e.FireEvent("UPDATE_MOUSEOVER_UNIT")
            local timer = e.state.timers[#e.state.timers]
            eq(timer.delay, 1)
            units.mouseover.dead = true
            e.FireEvent("UNIT_HEALTH", "mouseover")
            eq(b:IsShown(), true, "the dead goblin is not the rare")
            return timer
        end
        local first = cross()
        e.state.now = e.state.now + 0.25
        units.mouseover = rare
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        e.state.now = e.state.now + 0.25
        local second = cross()
        e.state.now = e.state.now + 0.5
        first.cb()
        eq(b:IsShown(), true, "the previous crossing ended on the rare")
        spawn(e, units, 2, "Zerillis")
        e.state.now = e.state.now + 0.5
        second.cb()
        eq(b:IsShown(), true)
        eq(f.title:GetText(), "Zerillis")
        press(b)
        eq(e.state.secureClicks[1].macro, "/targetexact [nocombat] Zerillis")
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("Moving from a rare to the ground or a normal mob pauses a mouseover alert after plate loss", function()
        for _, event in ipairs({ "UPDATE_MOUSEOVER_UNIT", "ground", "click", "combat" }) do
            for _, hidden in ipairs({ true, false }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.instanceName = "Zul'Farrak"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                local f, b = spawn(e, units, 45, "Zerillis")
                units.mouseover = units.nameplate2
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                units.nameplate2 = nil
                e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
                eq(b:IsShown(), true)
                e.state.now = e.state.now + 0.25
                if event == "combat" then
                    e.state.combat = true
                    e.FireEvent("PLAYER_REGEN_DISABLED")
                end
                units.mouseover = { rank = "normal", name = "Sandfury Goblin", id = "Creature-46" }
                e.state.secretValues["Creature-46"] = hidden
                if event == "combat" then
                    e.state.combat = false
                    e.FireEvent("PLAYER_REGEN_ENABLED")
                elseif event == "click" then press(b)
                else
                    local first = #e.state.timers
                    if event == "ground" then units.mouseover = nil end
                    e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                    eq(b:IsShown(), true, "leaving the rare gives time to reach the button")
                    e.state.now = e.state.now + 1
                    for i = first + 1, #e.state.timers do e.state.timers[i].cb() end
                end
                eq(f:IsShown(), false, event)
                eq(b:IsShown(), false)
                eq(#e.state.secureClicks, 0)
                e.state.now = e.state.now + 13
                spawn(e, units, 45, "Zerillis")
                eq(b:IsShown(), true)
                eq(e.state.timers[#e.state.timers].delay, 9.75, event .. " hidden " .. tostring(hidden))
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("An active rare moves to its plate when identity protection changes between sources", function()
        for _, hidden in ipairs({ true, false }) do
            for _, source in ipairs({ "focus", "party1target", "softenemy", "mouseover" }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.instanceName = "Zul'Farrak"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                local row = mob(45, "Zerillis")
                local function protect(flag)
                    e.state.secretValues[row.name], e.state.secretValues[row.id] = flag, flag
                end
                protect(hidden)
                units[source] = row
                e.FireEvent("UNIT_NAME_UPDATE", source)
                local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
                local first = #e.state.timers
                e.state.now = e.state.now + 0.25
                if source == "mouseover" then
                    units.mouseover = nil
                    e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                else
                    e.state.combat = true
                    e.FireEvent("PLAYER_REGEN_DISABLED")
                end
                protect(not hidden)
                e.plate = { IsForbidden = function() return false end }
                units.nameplate2 = row
                e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
                eq(f.face:GetTexture(), "face-nameplate2", source)
                units[source] = nil
                e.FireEvent("UNIT_NAME_UPDATE", source)
                e.state.now = e.state.now + 1
                for i = first + 1, #e.state.timers do
                    local t = e.state.timers[i]
                    if t.scheduledAt + t.delay <= e.state.now then t.cb() end
                end
                eq(f:IsShown(), true, source)
                if source ~= "mouseover" then
                    eq(select(2, f:GetPoint()), e.plate)
                    e.state.combat = false
                    e.FireEvent("PLAYER_REGEN_ENABLED")
                end
                eq(b:IsShown(), true, source)
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A rare can return to a current report after protection changes but never to a different mob", function()
        for _, hidden in ipairs({ true, false }) do
            for _, identity in ipairs({ "same", "other name", "other GUID" }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                local row = mob(45, "Zerillis")
                e.state.secretValues[row.name], e.state.secretValues[row.id] = hidden, hidden
                units.focus = row
                e.FireEvent("PLAYER_FOCUS_CHANGED")
                local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
                e.state.secretValues[row.name], e.state.secretValues[row.id] = false, false
                units.nameplate2 = row
                e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
                eq(f.face:GetTexture(), "face-nameplate2")
                if identity == "same" then
                    e.state.secretValues[row.name], e.state.secretValues[row.id] = not hidden, not hidden
                else
                    units.focus = mob(46, identity == "other name" and "Dustwraith" or "Zerillis")
                    e.state.secretValues["Creature-46"] = identity == "other name"
                end
                units.nameplate2 = nil
                e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
                eq(b:IsShown(), identity == "same", identity)
                if identity == "same" then
                    eq(f.face:GetTexture(), "face-focus")
                    press(b)
                    eq(#e.state.secureClicks, 1)
                end
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("Leaving a rare alert without clicking can pause it even without a new mouseover event", function()
        for _, hidden in ipairs({ true, false }) do
            for _, withPlate in ipairs({ true, false }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                local row = mob(45, "Zerillis")
                if withPlate then
                    units.nameplate2 = row
                    e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
                end
                units.mouseover = row
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                local b = e.HIVEFarmRareTarget
                local first = #e.state.timers
                if withPlate then
                    units.nameplate2 = nil
                    e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
                end
                e.state.now = e.state.now + 0.25
                units.mouseover = nil
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                b._scripts.OnEnter(b)
                e.state.now = e.state.now + 2
                for i = first + 1, #e.state.timers do e.state.timers[i].cb() end
                eq(b:IsShown(), true)
                b._scripts.OnLeave(b)
                e.state.now = e.state.now + 13
                for i = first, #e.state.timers do e.state.timers[i].cb() end
                eq(b:IsShown(), false)
                units.nameplate3 = row
                e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
                eq(b:IsShown(), true)
                eq(e.state.timers[#e.state.timers].delay, 7.75)
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("Overshooting a rare alert gives the pointer time to return before pausing", function()
        for _, hidden in ipairs({ true, false }) do
            for _, back in ipairs({ true, false }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                local row = mob(45, "Zerillis")
                units.mouseover = row
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                local b = e.HIVEFarmRareTarget
                e.state.now = e.state.now + 0.25
                units.mouseover = nil
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                b._scripts.OnEnter(b)
                e.state.now = e.state.now + 0.125
                b._scripts.OnLeave(b)
                local timer = e.state.timers[#e.state.timers]
                e.state.now = e.state.now + 0.375
                eq(b:IsShown(), true)
                if back then b._scripts.OnEnter(b)
                else
                    units.mouseover = { name = "Goblin", rank = "normal", id = "Creature-4" }
                    e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                end
                e.state.now = e.state.now + 0.625
                timer.cb()
                eq(b:IsShown(), back)
                if not back then
                    e.state.now = e.state.now + 13
                    units.nameplate2 = row
                    e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
                    eq(e.state.timers[#e.state.timers].delay, 9.625)
                end
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A pointer-only rare stays visible across combat and keeps the original click after combat", function()
        for _, hidden in ipairs({ true, false }) do
            for _, start in ipairs({ "during", "before" }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 33
                e.state.instanceName = "Shadowfang Keep"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                e.state.secretValues.Gefell, e.state.secretValues["Creature-21"] = hidden, hidden
                local row = mob(21, "Gefell")
                e.UnitLevel = function(u) return units[u] == row and 21 or 0 end
                if start == "during" then
                    e.state.combat = true
                    e.FireEvent("PLAYER_REGEN_DISABLED")
                end
                units.mouseover = row
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                local f = e.HIVEFarmRareAlert
                e.state.now = e.state.now + 0.25
                units.mouseover = nil
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                if start == "before" then
                    e.state.combat = true
                    e.FireEvent("PLAYER_REGEN_DISABLED")
                end
                eq(f:IsShown(), true, start)
                eq(f:IsMouseClickEnabled(), false)
                eq(f.title:GetText(), "Gefell")
                if start == "during" then eq(e.HIVEFarmRareTarget, nil) end
                e.state.now = e.state.now + 5
                e.state.combat = false
                e.FireEvent("PLAYER_REGEN_ENABLED")
                local b = e.HIVEFarmRareTarget
                eq(b and b:IsShown(), true, start)
                press(b)
                eq(#e.state.secureClicks, 1)
                eq(e.state.secureClicks[1].macro:match("^[^\n]+"), "/targetexact [nocombat] Gefell")
                eq(#sounds, 1)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A party target spotted before entering range can keep a rare visible after its plate leaves", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        local row = mob(45, "Zerillis")
        row.far, units.party1target = true, row
        e.FireEvent("UNIT_TARGET", "party1")
        eq(#sounds, 0)
        row.far, units.nameplate2 = nil, row
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        local b = e.HIVEFarmRareTarget
        eq(b:IsShown(), true)
        press(b)
        eq(#e.state.secureClicks, 1)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("Holding a rare alert open does not extend its time on a later sighting", function()
        for _, hidden in ipairs({ true, false }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
            local row = mob(45, "Zerillis")
            units.mouseover = row
            e.FireEvent("UPDATE_MOUSEOVER_UNIT")
            local b = e.HIVEFarmRareTarget
            units.mouseover = nil
            e.FireEvent("UPDATE_MOUSEOVER_UNIT")
            b._scripts.OnEnter(b)
            e.state.now = e.state.now + 10
            e.state.timers[#e.state.timers].cb()
            e.state.now = e.state.now + 0.75
            eq(b:IsShown(), true)
            b._scripts.OnLeave(b)
            eq(b:IsShown(), false)
            e.state.now = e.state.now + 13
            e.state.timers[#e.state.timers].cb()
            units.nameplate2 = row
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
            eq(b:IsShown(), false)
            eq(#sounds, 1)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A completed rare alert stays quiet through changed identity protection", function()
        for _, hidden in ipairs({ true, false }) do
            for _, finish in ipairs({ "target", "timeout" }) do
                local e, n, units, sounds = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.state.instanceName = "Zul'Farrak"
                e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
                e.UnitIsUnit = function(a, b) return units[a] == units[b] end
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
                local f, b = spawn(e, units, 45, "Zerillis")
                if finish == "target" then
                    press(b)
                    units.target = units.nameplate2
                    e.FireEvent("PLAYER_TARGET_CHANGED")
                    units.target = nil
                    e.FireEvent("PLAYER_TARGET_CHANGED")
                else
                    e.state.now = e.state.now + 10
                    e.state.timers[#e.state.timers].cb()
                end
                eq(f:IsShown(), false)
                units.nameplate2 = nil
                e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
                e.state.now = e.state.now + 13
                e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = not hidden, not hidden
                units.nameplate3 = mob(45, "Zerillis")
                e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
                eq(#sounds, 1, finish .. " hidden " .. tostring(hidden))
                eq(f:IsShown(), false)
                eq(b:IsShown(), false)
                eq(next(n.Diagnostics), nil)
            end
        end
    end)

    test("A new rare of the same rank and level is not muted by a known different identity", function()
        for _, kind in ipairs({ "other GUID", "other name", "killed", "simultaneous", "over a minute" }) do
            local e, n, units, sounds = setup()
            local f = spawn(e, units, 45, "Zerillis")
            e.state.now = e.state.now + 10
            e.state.timers[#e.state.timers].cb()
            if kind == "killed" then
                units.nameplate2.dead = true
                e.FireEvent("UNIT_FLAGS", "nameplate2")
            end
            if kind ~= "simultaneous" then
                units.nameplate2 = nil
                e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            end
            e.state.now = e.state.now + (kind == "over a minute" and 61 or 13)
            local name = kind == "other GUID" and "Zerillis" or "Dustwraith"
            units.nameplate3 = mob(46, name)
            e.state.secretValues["Creature-46"] = kind ~= "other GUID"
            e.state.secretValues[name] = kind ~= "other name" and kind ~= "other GUID"
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
            eq(f:IsShown(), true, kind)
            eq(f.title:GetText(), name, kind)
            eq(#sounds, 2, kind)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A protected rare returns immediately via mouseover during the chime cooldown", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        local f, b = spawn(e, units, 45, "Zerillis")
        local row = units.nameplate2
        e.state.now = e.state.now + 0.25
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.now = e.state.now + 0.5
        units.mouseover = row
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        eq(f:IsShown(), true)
        eq(e.state.timers[#e.state.timers].delay, 9.75)
        units.mouseover = nil
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        press(b)
        eq(#e.state.secureClicks, 1)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("A returning rare plate can precede unit visibility, but a removed plate cannot come back on a timer", function()
        for _, removed in ipairs({ true, false }) do
            local e, n, units, sounds = setup()
            local f, b = spawn(e, units, 45)
            local row = units.nameplate2
            e.state.now = e.state.now + 0.25
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            e.state.now = e.state.now + 1
            units.nameplate3 = row
            row.far = true
            local count = #e.state.timers
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
            eq(b:IsShown(), false)
            if removed then e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate3") end
            row.far = false
            e.state.now = e.state.now + 0.5
            for i = count + 1, #e.state.timers do e.state.timers[i].cb() end
            eq(f:IsShown(), not removed)
            eq(b:IsShown(), not removed)
            eq(#sounds, 1)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A rare plate returning within the click window restores only the remaining time without a chime", function()
        for _, hidden in ipairs({ false, true }) do
            local e, n, units, sounds = setup()
            e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = hidden, hidden
            local f = spawn(e, units, 45, "Zerillis")
            local first = e.state.timers[#e.state.timers]
            e.state.now = e.state.now + 1
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            eq(f:IsShown(), false)
            e.state.now = e.state.now + 1
            units.nameplate3 = mob(45, "Zerillis")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
            eq(f:IsShown(), true)
            eq(#sounds, 1)
            local resumed = e.state.timers[#e.state.timers]
            eq(resumed.delay, 9, "one second visible, one second out of sight")
            e.state.now = e.state.now + 8
            first.cb()
            eq(f:IsShown(), true)
            e.state.now = e.state.now + 1
            resumed.cb()
            eq(f:IsShown(), false)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("An outdoor rare stays quiet until a minute after it leaves sight", function()
        local e, n, units, sounds = setup()
        spawn(e, units, 1)
        e.state.now = e.state.now + 75
        e.state.timers[#e.state.timers].cb()
        units.mouseover = units.nameplate2
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        eq(#sounds, 1, "the plate was visible throughout")
        units.mouseover = nil
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        e.state.now = e.state.now + 75
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.now = e.state.now + 59
        spawn(e, units, 1)
        eq(#sounds, 1, "the absence was less than a minute")
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.now = e.state.now + 61
        spawn(e, units, 1)
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare stays clickable through a focus token after its nameplate disappears", function()
        local e, n, units, sounds = setup()
        local f, b = spawn(e, units, 1)
        units.focus = units.nameplate2
        e.FireEvent("PLAYER_FOCUS_CHANGED")
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        eq(f:IsShown(), true)
        eq(b:IsShown(), true)
        press(b)
        eq(#e.state.secureClicks, 1)
        units.focus = mob(2)
        press(b)
        eq(#e.state.secureClicks, 1, "the focus token was reused")
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("Instance rares stay quiet through the portal until a reset", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType = true, "party"
        local f, b = spawn(e, units, 1)
        e.FireEvent("PLAYER_LEAVING_WORLD")
        eq(f:IsShown(), false)
        eq(b:IsShown(), false)
        n.Emit("INSTANCE_REENTERED", 209, "Zul'Farrak", e.state.now)
        spawn(e, units, 1)
        eq(#sounds, 1)
        n.Emit("INSTANCES_RESET")
        spawn(e, units, 1)
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("Hidden rare identity survives plate changes, a short portal trip and a reset", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        local row = mob(45, "Zerillis")
        for i = 1, 5 do
            local unit = "nameplate" .. (2 + i % 2)
            units[unit] = row
            e.FireEvent("NAME_PLATE_UNIT_ADDED", unit)
            eq(#sounds, 1)
            eq(e.HIVEFarmRareAlert:IsShown(), i == 1)
            e.state.now = e.state.now + 12
            if i == 1 then e.state.timers[#e.state.timers].cb() end
            units[unit] = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", unit)
            e.state.now = e.state.now + 3
        end
        e.FireEvent("PLAYER_LEAVING_WORLD")
        n.Emit("INSTANCE_REENTERED", 209, "Zul'Farrak", e.state.now)
        spawn(e, units, 45, "Zerillis")
        eq(#sounds, 1)
        n.Emit("INSTANCES_RESET")
        spawn(e, units, 45, "Zerillis")
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("A second rare at the same level still shows on a distinct plate or after a kill", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        for _, name in ipairs({ "Zerillis", "Dustwraith", "Sandarr", "Creature-45" }) do e.state.secretValues[name] = true end
        local f = spawn(e, units, 45, "Zerillis")
        units.nameplate4 = mob(45, "Dustwraith")
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
        eq(f.title:GetText(), "Dustwraith")
        eq(#sounds, 1, "simultaneous plates need only one chime")
        for _, unit in ipairs({ "nameplate2", "nameplate4" }) do
            units[unit].dead = true
            e.FireEvent("UNIT_FLAGS", unit)
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", unit)
        end
        e.state.now = e.state.now + 12
        spawn(e, units, 45, "Sandarr")
        eq(f.title:GetText(), "Sandarr")
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare first spotted through the player's own target still alerts without a nameplate", function()
        local e, n, units, sounds = setup()
        units.target = mob(45)
        e.FireEvent("PLAYER_TARGET_CHANGED")
        eq(#sounds, 1)
        eq(e.HIVEFarmRareAlert:IsShown(), true)
        e.FireEvent("UNIT_NAME_UPDATE", "target")
        eq(e.HIVEFarmRareAlert:IsShown(), true)
        e.plate = { IsForbidden = function() return false end }
        units.nameplate2 = units.target
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        eq(e.HIVEFarmRareAlert:IsShown(), false)
        eq(e.HIVEFarmRareMark:IsShown(), true)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("The rare already targeted by the player stays quiet when its plate returns", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType = true, "party"
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        e.UnitIsUnit = function(a, b) return units[a] == units[b] end
        local f = spawn(e, units, 45, "Zerillis")
        units.target = units.nameplate2
        e.FireEvent("PLAYER_TARGET_CHANGED")
        eq(f:IsShown(), false)
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.state.combat = true
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.now = e.state.now + 105
        e.FireEvent("UNIT_NAME_UPDATE", "target")
        units.mouseover = units.target
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        eq(#sounds, 1, "the player still targets this rare")
        units.nameplate3 = units.target
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
        eq(f:IsShown(), false)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("Combat starts moving the rare marker before lockdown takes effect", function()
        local e, n, units = setup()
        local f = spawn(e, units, 1)
        e.plate = e.CreateFrame("Frame", nil, e.UIParent)
        e.plate.IsForbidden = function() return false end
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(select(2, f:GetPoint()), e.plate)
        eq(f.title:IsShown(), false)
        eq(f:IsMouseClickEnabled(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("A late rare name also works for a party target, then prefers a stable plate", function()
        local e, n, units, sounds = setup()
        local row = mob(1)
        units.party1target = row
        row.rank = "normal"
        e.FireEvent("UNIT_TARGET", "party1")
        eq(#sounds, 0)
        row.rank = "rare"
        e.FireEvent("UNIT_NAME_UPDATE", "party1target")
        eq(#sounds, 1)
        units.nameplate2 = row
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        units.party1target = nil
        e.FireEvent("UNIT_TARGET", "party1")
        press(e.HIVEFarmRareTarget)
        eq(e.state.secureClicks[1].macro, "/targetexact [nocombat] Sandarr Dunereaver")
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare clicks revalidate the sighting and cancel a held action if another rare appears", function()
        local e, n, units = setup()
        local f, b = spawn(e, units, 1)
        b._scripts.OnMouseDown(b)
        spawn(e, units, 2)
        b:Click()
        eq(#e.state.secureClicks, 0)
        units.nameplate2 = mob(3)
        press(b)
        eq(f:IsShown(), false)
        spawn(e, units, 4)
        units.nameplate2.dead = true
        press(b)
        spawn(e, units, 5)
        e.state.now = e.state.now + 11
        press(b)
        eq(#e.state.secureClicks, 0)
        spawn(e, units, 6, "Bad\n/cleartarget")
        eq(b:IsShown(), false)
        units.mouseover = mob(7, "Zul'jin")
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        units.mouseover = nil
        press(b)
        eq(e.state.secureClicks[1].macro, "/targetexact [nocombat] Zul'jin")
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare settings let you drag a preview, recenter it, hear each sound and mute alerts", function()
        for _, loc in ipairs({ "deDE", "enUS", "koKR" }) do
            local e, n, units, sounds = setup(loc)
            n.Window.Show("hud")
            local p
            for _, f in ipairs(e.state.frames) do
                if f.rareSettings then p = f end
            end
            local function open()
                p.rareSettings:Click()
                local m = e.HIVEFarmRareMenu
                assert(m and m:IsShown(), "open the HIVE menu")
                eq(select(2, m:GetPoint()), p.rareSettings)
                return m
            end
            local L, m = n.L, open()
            eq(m.rareTone.buttons[1].fs:GetText(), L.RARE_CHIME)
            eq(m.rareVolume.buttons[1].fs:GetText(), L.RARE_SOFT)
            eq(n.db.hud.rareTone, "chime")
            eq(n.db.hud.rareVolume, "normal")
            m.move:Click()
            eq(m:IsShown(), false)
            local f = e.HIVEFarmRareAlert
            eq(f.rank:GetText(), L.RARE_DRAG)
            eq(f:GetHeight(), 82)
            assert(f:GetWidth() >= 262)
            eq(f.face:GetWidth(), 48)
            eq(e.HIVEFarmRareTarget, nil)
            f._scripts.OnDragStart(f)
            f.GetCenter = function() return 600, 225 end
            f._scripts.OnDragStop(f)
            open().move:Click()
            position(f, e.UIParent, -200, -225)
            open().center:Click()
            position(f, e.UIParent, 0, 135)
            f._scripts.OnMouseUp(f)
            eq(f:IsShown(), false)
            eq(#sounds, 0)
            open().rareTone.buttons[2]:Click()
            eq(m:IsShown(), true, "compare sounds without reopening the menu")
            eq(sounds[1][1], n.Media.RARE_SOUNDS.double.normal)
            m.rareVolume.buttons[1]:Click()
            eq(sounds[2][1], n.Media.RARE_SOUNDS.double.soft)
            m.rareTone.buttons[3]:Click()
            eq(sounds[3][1], n.Media.RARE_SOUNDS.tick.soft)
            m.rareVolume.buttons[3]:Click()
            spawn(e, units, 8)
            eq(f:IsShown(), true)
            eq(#sounds, 3)
            p.tRare:Click()
            eq(f:IsShown(), false)
            eq(p.rareSettings:IsShown(), false)
            spawn(e, units, 9)
            eq(f:IsShown(), false)
            p.tRare.sw:Click()
            eq(p.rareSettings:IsShown(), true)
            eq(n.db.hud.rareVolume, "off")
            eq(m:IsShown(), false)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Rare and font menus share HIVE styling, outside clicks and the window Escape slot", function()
        local e, n = setup()
        n.Window.Show("hud")
        local p
        for _, f in ipairs(e.state.frames) do
            if f.rareSettings then p = f end
        end
        local function escapeSlot(expected)
            local found = 0
            for _, name in ipairs(e.UISpecialFrames) do
                if name == "HIVEFarmWindow" or name == "HIVEFarmRareMenu" or name == "HIVEFarmFontMenu" then
                    eq(name, expected)
                    found = found + 1
                end
            end
            eq(found, 1)
        end
        p.rareSettings:Click()
        local m = e.HIVEFarmRareMenu
        escapeSlot("HIVEFarmRareMenu")
        m._mouseOver = true
        e.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        eq(m:IsShown(), true)
        m._mouseOver = false
        e.FireEvent("GLOBAL_MOUSE_DOWN", "RightButton")
        eq(m:IsShown(), false)
        escapeSlot("HIVEFarmWindow")
        p.fontBtn:Click()
        escapeSlot("HIVEFarmFontMenu")
        p.rareSettings:Click()
        eq(e.HIVEFarmFontMenu:IsShown(), false)
        escapeSlot("HIVEFarmRareMenu")
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        eq(m:IsShown(), false)
        escapeSlot("HIVEFarmWindow")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        p.rareSettings:Click()
        eq(m:IsShown(), true)
        n.Window.SelectTab("session")
        eq(m:IsShown(), false)
        escapeSlot("HIVEFarmWindow")
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare clicks stay disabled without a visibility driver and recover on a later sighting", function()
        local e, n, units = setup()
        e.state.noFace = true
        for i, why in ipairs({ "error", "false" }) do
            e.state.driverFailure = why
            local f, b = spawn(e, units, i)
            eq(b:IsShown(), false)
            eq(b:GetAttribute("type1"), nil)
            eq(f.level:GetText(), "60")
        end
        e.state.driverFailure, e.state.noFace = nil, false
        local f, b = spawn(e, units, 3)
        eq(f.level:IsShown(), false)
        eq(b:IsShown(), true)
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare combat markers never move or arm a protected button during combat", function()
        local e, n, units, sounds = setup()
        local f, b = spawn(e, units, 1)
        eq(e.state.stateDrivers[b].cond, "[combat] hide")
        e.plate = e.CreateFrame("Frame", nil, e.UIParent)
        e.plate.IsForbidden = function() return false end
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        b._shown = false -- the visibility driver
        spawn(e, units, 2, "Dustwraith")
        eq(select(2, f:GetPoint()), e.plate)
        eq(f:IsMouseClickEnabled(), false)
        eq(b:IsShown(), false)
        eq(#sounds, 2)
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(b:GetAttribute("macrotext1"), "/targetexact [nocombat] Dustwraith")
        e.state.combat = true
        e.plate.IsForbidden = function() return true end
        e.FireEvent("PLAYER_REGEN_DISABLED")
        position(f, e.UIParent, 0, 135)
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(b:IsShown(), false)
        eq(next(n.Diagnostics), nil)
    end)

    test("A rare in combat stays on its plate without repeated chimes when comparisons are restricted", function()
        local e, n, units, sounds = setup()
        e.state.combat = true
        e.state.secretValues.Zerillis, e.state.secretValues["Creature-45"] = true, true
        e.plate = e.CreateFrame("Frame", nil, e.UIParent)
        e.plate.IsForbidden = function() return false end
        e.C_NamePlate.GetNamePlateForUnit = function(unit)
            if unit == "nameplate2" then return e.plate end
        end
        local f = spawn(e, units, 45, "Zerillis")
        units.mouseover, units.target, units.party1target = units.nameplate2, units.nameplate2, units.nameplate2
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        e.FireEvent("PLAYER_TARGET_CHANGED")
        e.FireEvent("UNIT_TARGET", "party1")
        eq(#sounds, 1)
        eq(select(2, f:GetPoint()), e.plate)
        eq(e.HIVEFarmRareTarget, nil)
        e.state.now = e.state.now + 15
        e.state.timers[#e.state.timers].cb()
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        e.FireEvent("UNIT_CLASSIFICATION_CHANGED", "nameplate2")
        eq(f:IsShown(), false)
        eq(#sounds, 1)
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare identities load on combat exit and a brief plate interruption does not replay the chime", function()
        local e, n, units, sounds = setup()
        e.state.combat, e.state.secretValues.sealed = true, true
        e.C_NamePlate.GetNamePlateForUnit = function() error("plate is no longer available") end
        local row = { rank = "rare", id = "sealed", name = "sealed" }
        units.nameplate2 = row
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        local f = e.HIVEFarmRareAlert
        position(f, e.UIParent, 0, 135)
        eq(e.HIVEFarmRareTarget, nil)
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        eq(f:IsShown(), true)
        eq(#sounds, 1)
        e.state.combat, row.id, row.name = false, "Creature-4", "Zerillis"
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(#sounds, 1)
        eq(f.title:GetText(), "Zerillis")
        local b = e.HIVEFarmRareTarget
        eq(b:IsShown(), true)
        b._scripts.OnDragStart(b)
        f.GetCenter = function() return 900, 225 end
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        e.FireEvent("PLAYER_LEAVING_WORLD")
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(f:IsShown(), false)
        eq(b:IsShown(), false)
        spawn(e, units, 6)
        position(f, e.UIParent, 100, -225)
        eq(next(n.Diagnostics), nil)
    end)

    test("Switching target from a target-only rare to a plated rare clears the old alert cleanly", function()
        local e, n, units, sounds = setup()
        e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
        e.plate = e.CreateFrame("Frame", nil, e.UIParent)
        e.plate.IsForbidden = function() return false end
        e.UnitIsUnit = function(a, b) return units[a] == units[b] end
        local rareB = mob(2, "Dustwraith")
        units.nameplate2 = rareB
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
        e.state.now = e.state.now + 11
        e.state.timers[#e.state.timers].cb()
        local rareA = mob(1, "Zerillis")
        units.target = rareA
        e.FireEvent("PLAYER_TARGET_CHANGED")
        local f = e.HIVEFarmRareAlert
        eq(f:IsShown(), true)
        eq(f.title:GetText(), "Zerillis")
        eq(f._events.UNIT_HEALTH, "target")
        -- Switch target directly from target-only Rare A to already plated Rare B.
        units.target = rareB
        e.FireEvent("PLAYER_TARGET_CHANGED")
        local mark = e.HIVEFarmRareMark
        eq(mark:IsShown(), true)
        eq(mark.unit, "nameplate2")
        eq(f:IsShown(), false, "target-only alert must clear when switching to a plated rare")
        eq(f._events.UNIT_HEALTH, nil)
        eq(f._events.UNIT_PORTRAIT_UPDATE, nil)
        -- Rare B dying must clear Rare B's mark without forgetting Rare A.
        rareB.dead = true
        e.FireEvent("UNIT_HEALTH", "target")
        eq(mark:IsShown(), false)
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.secretValues["Creature-1"] = true
        units.nameplate3 = rareA
        e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
        eq(f:IsShown(), false, "Rare A stays remembered even after Rare B died")
        eq(#sounds, 2)
        eq(next(n.Diagnostics), nil)
    end)

    test("Direct token switch onto an already seen or targeted rare clears the previous alert instead of mixing mobs", function()
        for _, scenario in ipairs({ "duplicate", "targeted", "displayOnly" }) do
            for _, source in ipairs({ "focus", "party1target", "softenemy", "mouseover", "target" }) do
                local e, n, units = setup()
                e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
                e.UnitIsUnit = function(a, b) return units[a] == units[b] end
                local rareB = mob(46, "Dustwraith")
                if scenario == "targeted" then
                    if source == "target" then rareB = nil end
                end
                if rareB then
                    units.nameplate4 = rareB
                    e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
                    e.state.now = e.state.now + 11
                    e.state.timers[#e.state.timers].cb()
                    if scenario == "targeted" then
                        units.target = rareB
                        e.FireEvent("PLAYER_TARGET_CHANGED")
                    else
                        units.nameplate4 = nil
                        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate4")
                    end
                    local rareA = mob(45, "Zerillis")
                    if scenario == "displayOnly" then
                        e.state.secretValues.Zerillis = true
                        e.state.secretValues.Dustwraith = true
                    end
                    units[source] = rareA
                    local fire = function()
                        if source == "focus" then e.FireEvent("PLAYER_FOCUS_CHANGED")
                        elseif source == "party1target" then e.FireEvent("UNIT_TARGET", "party1")
                        elseif source == "softenemy" then e.FireEvent("PLAYER_SOFT_ENEMY_CHANGED")
                        elseif source == "mouseover" then e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                        else e.FireEvent("PLAYER_TARGET_CHANGED") end
                    end
                    fire()
                    local f, b = e.HIVEFarmRareAlert, e.HIVEFarmRareTarget
                    eq(f:IsShown(), true, scenario .. " " .. source)
                    eq(f.title:GetText(), "Zerillis", scenario .. " " .. source)
                    units[source] = rareB
                    fire()
                    eq(f:IsShown(), false, "previous alert cleared on token switch: " .. scenario .. " " .. source)
                    if b then eq(b:IsShown(), false) end
                    eq(f._events.UNIT_HEALTH, nil)
                    eq(f._events.UNIT_PORTRAIT_UPDATE, nil)
                    e.FireEvent("UI_SCALE_CHANGED")
                    eq(f:IsShown(), false, "repaint never paints rare B onto rare A")
                    eq(next(n.Diagnostics), nil)
                end
            end
        end
    end)

    test("Targeting a rare in combat dismisses an alert first spotted out of combat via mouseover or party target", function()
        for _, source in ipairs({ "mouseover", "mouseover_goblin", "party1target" }) do
            local e, n, units = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            local rareA = mob(45, "Zerillis")
            local rareB = mob(46, "Dustwraith")
            e.UnitIsUnit = function(a, b)
                if a == "party1target" and e.state.combat then error("restricted") end
                return units[a] == units[b]
            end
            if source == "party1target" then
                units.party1target = rareA
                e.FireEvent("UNIT_TARGET", "party1")
            else
                units.mouseover = rareA
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
                units.mouseover = source == "mouseover_goblin"
                    and { id = "Creature-99", name = "Goblin", rank = "normal" } or nil
                e.FireEvent("UPDATE_MOUSEOVER_UNIT")
            end
            local f = e.HIVEFarmRareAlert
            eq(f:IsShown(), true, source)
            e.state.combat = true
            e.FireEvent("PLAYER_REGEN_DISABLED")
            -- Combat hides target GUID while name may remain readable (or hidden).
            e.state.secretValues["Creature-45"] = true
            e.state.secretValues["Creature-46"] = true
            units.target = rareB
            e.FireEvent("PLAYER_TARGET_CHANGED")
            eq(f:IsShown(), true, source .. " must not dismiss when targeting a different rare")
            units.target = rareA
            e.FireEvent("PLAYER_TARGET_CHANGED")
            eq(f:IsShown(), false, source .. " must dismiss when targeting the alerted rare in combat")
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A second already seen rare plate disarms a display-only click alert and PreClick repaints on mismatch", function()
        for _, alreadyTargeted in ipairs({ false, true }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.secretValues.Zerillis, e.state.secretValues.Dustwraith = true, true
            e.state.secretValues["Creature-45"], e.state.secretValues["Creature-46"] = true, true
            e.UnitIsUnit = function(a, b) return units[a] == units[b] end
            e.UnitLevel = function(u) return units[u] and units[u].level or 45 end
            local plates = {}
            for _, uid in ipairs({ "nameplate2", "nameplate4" }) do
                local p = e.CreateFrame("Frame", nil, e.UIParent)
                p.IsForbidden = function() return false end
                plates[uid] = p
            end
            e.C_NamePlate.GetNamePlateForUnit = function(u) return plates[u] end
            -- First see Dustwraith (level 46) so it becomes a duplicate on return.
            local dust = mob(46, "Dustwraith")
            dust.level = 46
            units.nameplate4 = dust
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
            e.state.now = e.state.now + 11
            e.state.timers[#e.state.timers].cb()
            units.nameplate4 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate4")
            if alreadyTargeted then
                units.target = dust
                e.FireEvent("PLAYER_TARGET_CHANGED")
            end
            -- Now Zerillis (level 45) appears alone -> clickable display-only alert.
            local f, b = spawn(e, units, 45, "Zerillis")
            eq(b:IsShown(), true)
            eq(f.title:IsShown(), true)
            -- Dustwraith's plate returns (duplicate / already targeted) -> must disarm click and move to plate!
            units.nameplate4 = dust
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
            eq(b:IsShown(), false, "dead display-only button disarmed immediately")
            eq(select(2, f:GetPoint()), plates.nameplate2, "alert moved onto Zerillis plate")
            eq(f.title:IsShown(), false)
            -- When Dustwraith leaves again, Zerillis becomes clickable again.
            units.nameplate4 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate4")
            eq(b:IsShown(), true)
            -- Also verify PreClick repaints and stays disarmed if exactMacro mismatches at click time.
            e.state.instanceID = 99999
            press(b)
            eq(#e.state.secureClicks, 0)
            eq(b:IsShown(), false, "PreClick disarms mismatched display-only button")
            eq(b:GetAttribute("type1"), nil, "PostClick does not re-arm a hidden button")
            eq(select(2, f:GetPoint()), plates.nameplate2)
            eq(#sounds, 2)
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("A dungeon rare stays muted beyond a minute when combat toggles GUID visibility until death or reset", function()
        for _, combatFirst in ipairs({ false, true }) do
            local e, n, units, sounds = setup()
            e.state.inInstance, e.state.instanceType, e.state.instanceID = true, "party", 209
            e.state.instanceName = "Zul'Farrak"
            e.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            e.state.secretValues["Creature-45"] = combatFirst
            local f = spawn(e, units, 45, "Zerillis")
            eq(#sounds, 1)
            e.state.now = e.state.now + 11
            e.state.timers[#e.state.timers].cb()
            if combatFirst then
                -- Sighted OOC once (readable GUID must not downgrade math.huge back to now + 60)
                e.state.secretValues["Creature-45"] = false
                e.FireEvent("UNIT_NAME_UPDATE", "nameplate2")
            end
            units.nameplate2 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
            e.state.now = e.state.now + 120
            e.state.secretValues["Creature-45"] = true
            units.nameplate3 = mob(45, "Zerillis")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
            eq(#sounds, 1, "no re-alert after 120s in same dungeon when GUID turns secret")
            eq(f:IsShown(), false)
            -- Death clears the mute (and reset also clears the mute)
            units.nameplate3.dead = true
            e.FireEvent("UNIT_FLAGS", "nameplate3")
            units.nameplate3 = nil
            e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate3")
            units.nameplate4 = mob(45, "Zerillis")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
            eq(#sounds, 2, "fresh spawn after death alerts again")
            n.Emit("INSTANCES_RESET")
            units.nameplate4 = mob(45, "Zerillis")
            e.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
            eq(#sounds, 3, "instance reset clears dungeon mute")
            eq(next(n.Diagnostics), nil)
        end
    end)

    test("Disabling rare alerts unregisters every rare event and re-enabling in combat syncs lockdown state", function()
        local rareEvents = {
            "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
            "UNIT_CLASSIFICATION_CHANGED", "UNIT_NAME_UPDATE",
            "UNIT_FLAGS", "UNIT_PORTRAIT_UPDATE", "UNIT_TARGET",
            "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
            "UPDATE_MOUSEOVER_UNIT", "PLAYER_SOFT_ENEMY_CHANGED",
        }
        local function listenersFor(env, ev)
            local found = {}
            for _, frame in ipairs(env.state.frames) do
                if frame._events[ev] ~= nil then found[#found + 1] = frame._events[ev] end
            end
            return found
        end

        -- 1. Starting with rareAlert = false registers zero rare events.
        local eOff = setup("enUS", { hud = { rareAlert = false } })
        for _, ev in ipairs(rareEvents) do
            eq(#listenersFor(eOff, ev), 0, "boot disabled: " .. ev)
        end

        -- 2. Active -> disabled unregisters everything; re-enabling in combat syncs fighting flag safely.
        local e, n, units = setup()
        e.plate = e.CreateFrame("Frame", nil, e.UIParent)
        e.plate.IsForbidden = function() return false end
        local f, b = spawn(e, units, 1)
        eq(f:IsShown(), true)
        eq(b:IsShown(), true)
        n.Rares.SetEnabled(false)
        for _, ev in ipairs(rareEvents) do
            eq(#listenersFor(e, ev), 0, "disabled: " .. ev)
        end
        -- Enter combat while disabled, then re-enable while still in combat.
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        n.Rares.SetEnabled(true)
        eq(#listenersFor(e, "NAME_PLATE_UNIT_ADDED"), 1)
        eq(#listenersFor(e, "UNIT_FLAGS"), 0, "UNIT_FLAGS stays off until a rare is active or on a plate")
        -- Spawning a rare now must treat combat as active and never touch the protected button.
        spawn(e, units, 2, "Dustwraith")
        eq(select(2, f:GetPoint()), e.plate)
        eq(b:IsShown(), false)
        e.state.combat = false
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(b:IsShown(), true)
        eq(b:GetAttribute("macrotext1"), "/targetexact [nocombat] Dustwraith")
        eq(next(n.Diagnostics), nil)
    end)

    test("Rare alerts scope UNIT_FLAGS, UNIT_PORTRAIT_UPDATE and party UNIT_TARGET for raid performance", function()
        local e, n, units, sounds = setup()
        local function countEvent(ev)
            local globalCount, unitsList = 0, {}
            for _, frame in ipairs(e.state.frames) do
                local flt = frame._events[ev]
                if flt == true then
                    globalCount = globalCount + 1
                elseif type(flt) == "string" then
                    unitsList[flt] = (unitsList[flt] or 0) + 1
                end
            end
            return globalCount, unitsList
        end

        -- Idle state: no UNIT_FLAGS, no global UNIT_PORTRAIT_UPDATE, party1..4 only for UNIT_TARGET.
        eq(select(1, countEvent("UNIT_FLAGS")), 0, "UNIT_FLAGS unregistered when idle")
        eq(select(1, countEvent("UNIT_PORTRAIT_UPDATE")), 0, "UNIT_PORTRAIT_UPDATE never global")
        local globalUT, unitUT = countEvent("UNIT_TARGET")
        eq(globalUT, 0, "UNIT_TARGET never global")
        for i = 1, 4 do eq(unitUT["party" .. i], 1, "party" .. i .. " unit event registered") end

        -- Preview does not register UNIT_FLAGS, and building the card sets its title font once.
        local titleFonts, origSetFont = 0, n.Media.SetFont
        n.Media.SetFont = function(fs, sz, ...)
            if sz == 24 then titleFonts = titleFonts + 1 end
            return origSetFont(fs, sz, ...)
        end
        n.Rares.Preview(false)
        eq(titleFonts, 1, "card title sets its font once without double SetFont")
        eq(select(1, countEvent("UNIT_FLAGS")), 0, "preview does not need UNIT_FLAGS")
        n.Rares.EndPreview()

        -- Raid unit traffic causes zero UnitClassification lookups.
        local checks = 0
        local origClass = e.UnitClassification
        e.UnitClassification = function(u)
            checks = checks + 1
            return origClass(u)
        end
        for i = 1, 40 do
            e.FireEvent("UNIT_TARGET", "raid" .. i)
            e.FireEvent("UNIT_TARGET", "raidpet" .. i)
            e.FireEvent("UNIT_NAME_UPDATE", "raid" .. i)
            e.FireEvent("UNIT_CLASSIFICATION_CHANGED", "raid" .. i)
            e.FireEvent("UNIT_FLAGS", "raid" .. i)
            e.FireEvent("UNIT_PORTRAIT_UPDATE", "raid" .. i)
        end
        eq(checks, 0, "raid events trigger zero rare classification checks")

        -- All four party members still detect rares cleanly.
        for i = 1, 4 do
            units["party" .. i .. "target"] = mob(100 + i, "PartyRare" .. i)
            e.FireEvent("UNIT_TARGET", "party" .. i)
            eq(e.HIVEFarmRareAlert.title:GetText(), "PartyRare" .. i)
            units["party" .. i .. "target"] = nil
            e.FireEvent("UNIT_TARGET", "party" .. i)
        end
        eq(#sounds, 4)
        eq(select(1, countEvent("UNIT_FLAGS")), 0, "UNIT_FLAGS unregistered again after party rares leave")

        -- Active plate registers UNIT_FLAGS and card-scoped UNIT_PORTRAIT_UPDATE, and cleans both up.
        local portraitCalls = 0
        local origPortrait = e.SetPortraitTexture
        e.SetPortraitTexture = function(tex, u)
            portraitCalls = portraitCalls + 1
            return origPortrait(tex, u)
        end
        local f = spawn(e, units, 55, "Zerillis")
        eq(select(1, countEvent("UNIT_FLAGS")), 1, "UNIT_FLAGS active while rare plate is visible")
        eq(f._events.UNIT_PORTRAIT_UPDATE, "nameplate2", "UNIT_PORTRAIT_UPDATE scoped to active unit")
        local beforePortrait = portraitCalls
        e.FireEvent("UNIT_PORTRAIT_UPDATE", "raid1")
        eq(portraitCalls, beforePortrait, "unrelated portrait update ignored")
        e.FireEvent("UNIT_PORTRAIT_UPDATE", "nameplate2")
        eq(portraitCalls, beforePortrait + 1, "active unit portrait update runs")
        -- After timeout, plate stays tracked so UNIT_FLAGS stays active until plate leaves.
        e.state.now = e.state.now + 11
        e.state.timers[#e.state.timers].cb()
        eq(f:IsShown(), false)
        eq(f._events.UNIT_PORTRAIT_UPDATE, nil, "card unregisters UNIT_PORTRAIT_UPDATE on clear")
        eq(select(1, countEvent("UNIT_FLAGS")), 1, "UNIT_FLAGS stays active while rare plate remains")
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        eq(select(1, countEvent("UNIT_FLAGS")), 0, "UNIT_FLAGS unregisters once last rare plate leaves")
        eq(next(n.Diagnostics), nil)
    end)

    test("Media.SetText after a restricted combat rare title never compares a secret GetText value", function()
        local e, n, units = setup()
        -- First sighting outside combat primes Media._farmReady and _farmLastText on card.title.
        local f = spawn(e, units, 71, "Dustwraith")
        eq(f.title:GetText(), "Dustwraith")
        units.nameplate2 = nil
        e.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate2")
        e.state.now = e.state.now + 70
        e.state.timers[#e.state.timers].cb()

        -- Combat sighting without a plate writes a restricted name directly to card.title.
        local secretName = "Dustwraith"
        e.state.secretValues[secretName] = true
        e.state.combat = true
        e.FireEvent("PLAYER_REGEN_DISABLED")
        units.mouseover = { guid = "Creature-0-0-0-0-7274-000072", name = secretName, rank = "rareelite", level = 48 }
        e.FireEvent("UPDATE_MOUSEOVER_UNIT")
        eq(f:IsShown(), true)
        eq(f.title._farmLastText, nil, "displayOnly clears cached Media text")

        -- Even if another caller had left _farmLastText set, Media.SetText guards both input and GetText against secrets.
        local plainCurChecked, secretTextChecked, setCalls = 0, 0, 0
        local origPlainStr, origIsSecret, origSetText = n.PlainStr, n.IsSecret, f.title.SetText
        local secretCur = "<secret-title>"
        e.state.secretValues[secretCur] = true
        n.PlainStr = function(v)
            if v == secretCur then plainCurChecked = plainCurChecked + 1 end
            return origPlainStr(v)
        end
        n.IsSecret = function(v)
            if v == secretCur then secretTextChecked = secretTextChecked + 1 end
            return origIsSecret(v)
        end
        f.title.SetText = function(self, value)
            setCalls = setCalls + 1
            return origSetText(self, value)
        end
        f.title._text = secretCur
        f.title._farmReady = true
        f.title._farmLastText = "Dustwraith"
        e.state.secretValues[secretName] = nil
        eq(n.Media.SetText(f.title, "Dustwraith"), true)
        assert(plainCurChecked > 0, "Media.SetText checks PlainStr on GetText before comparing")
        assert(setCalls > 0, "Media.SetText rewrites instead of trusting a secret GetText hit")
        eq(f.title:GetText(), "Dustwraith")

        -- Secret input value is checked via ns.IsSecret before any nil/string comparison.
        secretTextChecked = 0
        f.title._farmReady = true
        f.title._farmLastText = "Dustwraith"
        n.Media.SetText(f.title, secretCur)
        assert(secretTextChecked > 0, "Media.SetText checks IsSecret on input text before comparing")
        n.PlainStr, n.IsSecret, f.title.SetText = origPlainStr, origIsSecret, origSetText

        -- Combat ends and the same readable name is written via Media.SetText cleanly.
        f.title._text = secretCur
        e.state.combat = false
        units.mouseover = { guid = "Creature-0-0-0-0-7274-000072", name = "Dustwraith", rank = "rareelite", level = 48 }
        e.FireEvent("PLAYER_REGEN_ENABLED")
        eq(f.title:GetText(), "Dustwraith")
        eq(next(n.Diagnostics), nil)
    end)
end
