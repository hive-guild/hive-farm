return function(test, eq, boot)
    local function tokens(text, pattern)
        local found = {}
        for token in text:gmatch(pattern) do found[#found + 1] = token end
        return table.concat(found, " ")
    end

    local function matchingText(key, english, text)
        assert(text and text ~= "", key)
        eq(tokens(text, "|c%x%x%x%x%x%x%x%x"), tokens(english, "|c%x%x%x%x%x%x%x%x"), key)
        eq(tokens(text, "|r"), tokens(english, "|r"), key)
        assert(not text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("|", 1, true), key)
        eq(tokens(text, "/hf%s*[a-z]*"), tokens(english, "/hf%s*[a-z]*"), key)
        if key == "DAY_FMT" then return end
        local fmt = "%%[%d%.]*[sd%%]"
        eq(tokens(text, fmt), tokens(english, fmt), key)
        if text:find(fmt) then
            local args = {}
            for spec in text:gmatch(fmt) do
                if spec ~= "%%" then args[#args + 1] = spec:sub(-1) == "s" and "마법 옷감" or 34 end
            end
            assert(pcall(string.format, text, unpack(args)), key)
        end
    end

    test("Korean and German cover exactly the English keys, format arguments, colors and commands", function()
        local _, en = boot({ locale = "enUS" })
        local _, ko = boot({ locale = "koKR" })
        local _, de = boot({ locale = "deDE" })
        local _, other = boot({ locale = "frFR" })
        local count = 0
        for key, english in pairs(en.L) do
            count = count + 1
            eq(other.L[key], english, key)
            matchingText(key, english, english)
            matchingText(key, english, ko.L[key])
            matchingText(key, english, de.L[key])
        end
        eq(count, 556)
        eq(ko.L.MERCHANT_BOP, "획귀")
        eq(ko.L.PART_DROP_FROM, "최소 금액")
        eq(ko.L.OPT_MIN_QUALITY, "전리품 집계 최소 등급")
        for key in pairs(ko.L) do assert(en.L[key], key) end
        for key in pairs(de.L) do assert(en.L[key], key) end
        eq(ko.L.DAY_FMT, "%m월 %d일")
        eq(ko.L.TOUR_ZONE, "스칼로맨스")
        eq(ko.L.DE_BTN_NAME, "마력 추출")
        eq(de.L.TAB_STATS, "Statistik")
        eq(en.L.TAB_STATS, "Stats")
        eq(ko.L.TAB_STATS, "통계")
        eq(ko.FormatCoins(12345678), "1,234g 56s 78c")
        eq(ko.FormatGPH(930000) .. ko.L.GPH_SUFFIX, "93g/시")
        eq(ko.FormatDuration(3632, true), "01:00:32")
        eq(ko.L.TIP_LOOT_MINUTES:format(31), "31분 전")
        eq(ko.L.KPI_GOAL_SUB:format(ko.FormatGoal(150), 30), "목표 150g · 30%")
    end)

    test("Korean client uses game fonts for every text style and no bundled Latin fallback", function()
        for _, locale in ipairs({ "koKR", "enUS", "deDE" }) do
            local e, n = boot({ locale = locale })
            for _, style in ipairs({ "title", "section", "body", "caps", "strong", "num" }) do
                for _, size in ipairs({ 12, 13, 16, 28 }) do
                    local fs = n.UI.Text(e.UIParent, size, nil, style)
                    local face, height = fs:GetFont()
                    eq(height, size)
                    if locale == "koKR" then
                        eq(face, "Fonts\\2002.ttf")
                        assert(n.Media.SetText(fs, "달빛마법사 · 아탈학카르 신전"))
                    else
                        assert(face:find("HIVEFarm\\Media\\Fonts", 1, true))
                    end
                end
            end
        end
    end)

    test("Korean chat loot, money and tooltip retain the link, count and source", function()
        local e, n = boot({ locale = "koKR", charName = "달빛마법사" })
        local link = "|cnIQ1:|Hitem:4338::::::::60:::::::|h[마법 옷감]|h|r"
        e.state.items[4338] = { id = 4338, link = link, name = "마법 옷감", quality = 1, icon = 132892,
            sellPrice = 250, bindType = 0, classID = 7 }
        n.HandleSlash("start")
        n.HUD.SetShown(true)
        e.FireEvent("CHAT_MSG_LOOT", e.LOOT_ITEM_SELF_MULTIPLE:format(link, 34))
        e.FireEvent("CHAT_MSG_MONEY", "획득: 12골드 34실버 56코퍼")
        local stats = n.Tracker.GetStats()
        eq(stats.rawCopper, 123456)
        eq(stats.gross, 131956)
        local tile
        for _, f in ipairs(e.state.frames) do if f.lootBlock then tile = f end end
        local row = tile.lootRows[1]
        eq(row.name:GetText(), "마법 옷감")
        eq(row.qty:GetText(), "×34")
        row._scripts.OnEnter(row)
        local tip = table.concat(e.GameTooltip.lines, " ")
        assert(tip:find("가치") and tip:find("상점"), tip)
        local raw, id, num, pushed = n.Tracker.ParseSelfLoot(e.LOOT_ITEM_PUSHED_SELF_MULTIPLE:format(link, 5))
        eq(raw, link); eq(id, 4338); eq(num, 5); eq(pushed, true)
        n.HandleSlash("goal 150"); eq(n.db.hud.goldGoal, 150)
        for _, cmd in ipairs({ "gold", "status", "help" }) do n.HandleSlash(cmd) end
        local chat = table.concat(e.state.chat, "\n")
        assert(chat:find("12g 34s 56c") and chat:find("획득 골드") and chat:find("/hf start") and chat:find("/hf price"), chat)
        eq(n.Instances.ID("줄파락"), 209)
        eq(n.Instances.ID("아탈학카르 신전"), 109)
        eq(n.Media.ZoneIcon("여명의 설원"), n.Media.ZoneIcon("Winterspring"))
    end)
end
