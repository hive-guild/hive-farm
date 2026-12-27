return function(test, eq, boot)
    local prefix = "Interface\\AddOns\\HIVEFarm\\Media\\Zones\\"

    test("Forever map identifiers, translated names and fallback labels agree", function()
        local _, n = boot()
        local zones = {
            [33] = "Shadowfang Keep", [34] = "The Stockade", [36] = "The Deadmines", [43] = "Wailing Caverns",
            [47] = "Razorfen Kraul", [48] = "Blackfathom Deeps", [70] = "Uldaman", [90] = "Gnomeregan",
            [109] = "Sunken Temple", [129] = "Razorfen Downs", [189] = "Scarlet Monastery", [209] = "Zul’Farrak",
            [229] = "Blackrock Spire", [230] = "Blackrock Depths", [249] = "Onyxias Hort", [289] = "Scholomance",
            [309] = "Zul'Gurub", [329] = "Stratholme", [349] = "Maraudon", [389] = "Der Flammenschlund",
            [409] = "Molten Core", [429] = "DÜSTERBRUCH", [469] = "Pechschwingenhort", [509] = "Ruins of Ahn'Qiraj",
            [531] = "Temple of Ahn'Qiraj", [533] = "Naxxramas", [2959] = "City of Dalaran", [2970] = "Die Versunkene Stadt",
            [2974] = "Die Schwarzschlundfeste", [2981] = "Hyjal Summit", [2994] = "Gefängnis von Alcaz",
            [2998] = "Excavation Site: Wetlands", [2999] = "Ruins of Lordaeron", [3001] = "Die Terrasse des Formers",
            [3039] = "Feste Krol’dok", [3052] = "The Barrow Deeps", [3065] = "Halle der Thanen",
        }
        local icons = {}
        for id, name in pairs(zones) do
            eq(n.Instances.ID(name), id, name)
            local path = n.Media.ZoneIcon(name)
            assert(path and not icons[path], "missing or duplicate icon for " .. name)
            icons[path] = true
            eq(n.Media.ZoneIcon("Instance", "inst:" .. id), path, name)
            eq(n.Media.ZoneIcon(nil, tostring(id)), path)
            eq(n.Media.ZoneIcon(nil, id), path)
        end
        eq(n.Media.ZoneIcon("Mount Hyjal"), prefix .. "hyjal-summit")
        eq(n.Media.ZoneIcon("The Blackmaw Hold"), prefix .. "blackmaw-hold")
        eq(n.Media.ZoneIcon("  HYJALGIPFEL   "), prefix .. "hyjal-summit")
        eq(n.Media.ZoneIcon("Barrow Deeps"), prefix .. "barrow-deeps")
        eq(n.Media.ZoneIcon("Mount Hyjal", "world:Mount Hyjal"), "Interface\\Icons\\Achievement_Zone_Mount Hyjal")
        eq(n.Media.ZoneIcon("Dalaran", "world:Dalaran"), nil)
        eq(n.Media.ZoneIcon("Maraudon", 3052), prefix .. "barrow-deeps")
        eq(n.Media.ZoneIcon("Unlisted", "inst:98765"), nil)
        eq(n.Media.ZoneIcon(nil), nil)
    end)

    test("Native portraits load once per row and recover from missing, rejected or incomplete images", function()
        local e, n = boot()
        local tex = e.UIParent:CreateTexture()
        local renders = 0
        e.SetPortraitTextureFromCreatureDisplayID = function(t, id)
            renders = renders + 1
            if id == 11070 then error("portrait offline") end
            if id == 144224 then return end
            t:SetTexture("model:" .. id)
        end
        for _ = 1, 120 do eq(n.Media.SetZone(tex, "Stratholme", "inst:329"), true) end
        eq(tex._texture, "model:10729")
        eq(renders, 1)
        n.Media.SetZone(tex, "Scholomance", 289)
        eq(tex._texture, prefix .. "scholomance")
        n.Media.SetZone(tex, "Excavation Site", 2998)
        eq(tex._texture, 134708)
        n.Media.SetZone(tex, "Hall of Thanes", 3065)
        eq(tex._texture, "model:142837")
        n.Media.SetZone(tex, "Mount Hyjal", 2981)
        eq(tex._texture, prefix .. "hyjal-summit")
        eq(n.Media.SetZone(tex, "Unknown"), false)
        local set = tex.SetTexture
        function tex:SetTexture(path, ...)
            if path == 236406 then return false end
            return set(self, path, ...)
        end
        n.Media.SetZone(tex, "Zul'Farrak", 209)
        eq(tex._texture, prefix .. "zul-farrak")
        e.SetPortraitTextureFromCreatureDisplayID = nil
        n.Media.SetZone(tex, "Stratholme", 329)
        eq(tex._texture, prefix .. "stratholme")
    end)

    test("Both tour layouts use Scholomance art anchored to the visible run time, with a matching fallback", function()
        for _, native in ipairs({ true, false }) do
            local e, n = boot({ savedDB = { schema = 3, tourSeen = true } })
            e.UIParent:SetScale(768 / 1080)
            local renders = 0
            e.SetPortraitTextureFromCreatureDisplayID = function(t, id)
                renders = renders + 1
                if native then t:SetTexture("model:" .. id) end
            end
            n.Tour.Show()
            local tour = e.HIVEFarmTour
            for _, mode in ipairs({ "compact", "micro", "compact" }) do
                n.Tour.SelectMode(mode)
                local micro = mode == "micro"
                local demo = micro and tour.demoMicro or tour.demoCompact
                eq(demo:IsShown(), true)
                eq(demo.runIcon:GetTexture(), native and "model:11070" or prefix .. "scholomance")
                eq(demo.runTime:GetText(), "09:42")
                local point, timer, edge, gap, y = demo.runIcon:GetPoint()
                eq(point, "RIGHT")
                eq(timer, demo.runTime)
                eq(edge, "LEFT")
                eq(gap, micro and -5 or -6)
                eq(y, 0, "our cut for 13 px already meets the middle")
            end
            for _, scale in ipairs({ 1.25, 1.5, 2, 1 }) do
                e.UIParent:SetScale(scale * 768 / 1080)
                n.Tour.Show()
                local offset = select(5, tour.demoCompact.runIcon:GetPoint())
                eq(offset, scale == 2 and 1 / scale or 0, "optical alignment at " .. scale)
                n.Tour.SelectMode("micro")
                local micro = tour.demoMicro.runIcon
                eq(micro:GetWidth(), scale == 2 and 17.5 or 17)
                eq(micro:GetWidth(), micro:GetHeight())
                eq(select(5, micro:GetPoint()), scale == 2 and -0.25 or 0)
            end
            eq(renders, 2, "switching layouts reuses each portrait")
            eq(#n.db.lockouts, 0)
        end
    end)

    test("The short name in a recent run leaves the full Blackmaw name in history, bests and stats", function()
        local e, n = boot({ locale = "deDE" })
        local name = "Die Schwarzschlundfeste"
        n.Tracker.StartSession()
        e.state.instanceName, e.state.instanceID = name, 2974
        e.state.inInstance, e.state.instanceType = true, "party"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        e.state.now = e.state.now + 780
        e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 12 Gold.")
        e.state.inInstance, e.state.instanceType = false, "none"
        e.FireEvent("ZONE_CHANGED_NEW_AREA")
        n.Window.Show("session")
        n.Window.Show("stats")
        n.Window.Show("session")
        local session, stats
        for _, f in ipairs(e.state.frames) do
            if f.slotRows then session = f end
            if f.colHeads then stats = f end
        end
        eq(session.pbRows[1].name:GetText(), "Schwarzschlundfeste")
        eq(session.pbRows[1]._recent.name, name)
        n.Window.SetRunsView("best")
        eq(session.pbRows[1].name:GetText(), name)
        n.Window.SetRunsView("recent")
        eq(session.pbRows[1].name:GetText(), "Schwarzschlundfeste")
        n.Window.Show("stats")
        eq(stats.rows[1].name:GetText(), name)
        eq(stats.rows[1].meta:GetText(), "1")
    end)

    test("Both raid icons reach active HUD, recap, session, PB and stats using only their Forever IDs", function()
        for id, slug in pairs({ [2981] = "hyjal-summit", [3052] = "barrow-deeps" }) do
            local e, n = boot()
            n.Tracker.StartSession()
            n.HUD.SetShown(true)
            e.state.instanceName, e.state.instanceID = "Untranslated raid", id
            e.state.inInstance, e.state.instanceType = true, "raid"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            local hud
            for _, f in ipairs(e.state.frames) do
                if f.runBlock then hud = f end
            end
            eq(hud.runIco._texture, prefix .. slug)
            e.state.now = e.state.now + 300
            e.FireEvent("CHAT_MSG_MONEY", "Ihr plündert 5 Gold.")
            e.state.inInstance, e.state.instanceType = false, "none"
            e.FireEvent("ZONE_CHANGED_NEW_AREA")
            eq(hud.runIco._texture, prefix .. slug)
            n.Window.Show("session")
            n.Window.Show("stats")
            local session, stats
            for _, f in ipairs(e.state.frames) do
                if f.slotRows then session = f end
                if f.colHeads then stats = f end
            end
            eq(stats.rows[1].ico._texture, prefix .. slug)
            eq(session.pbRows[1].bossIco._texture, prefix .. slug)
            n.Window.Show("session")
            n.Window.SetRunsView("best")
            eq(session.pbRows[1].bossIco._texture, prefix .. slug)
        end
    end)
end
