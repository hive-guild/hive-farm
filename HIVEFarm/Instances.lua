-- Forever instanceID catalog shared by group resets, live runs and saved rows.
-- icon = a Blizzard FileDataID, portrait = a CreatureDisplayID (different namespaces).
-- A local square image or a themed client icon remains available for inline tooltips.
local _, ns = ...
local Instances = {}
ns.Instances = Instances

local byID, byKey, byName, byRawName = {}, {}, {}, {}
local normCache, normCacheN = {}, 0
local tonumber, tostring, select = tonumber, tostring, select

local function normalize(name)
    if not ns.PlainStr(name) or name == "" then return end
    local hit = normCache[name]
    if hit ~= nil then return hit or nil end
    local trimmed = name:match("^%s*(.-)%s*$")
    local out
    if trimmed == "" then
        out = ""
    elseif trimmed:find("[\128-\255]") then
        out = trimmed:gsub("’", "'"):gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü"):lower()
    else
        out = trimmed:lower()
    end
    if #name <= 64 then
        if normCacheN >= 128 then normCache, normCacheN = {}, 0 end
        normCache[name] = out
        normCacheN = normCacheN + 1
    end
    return out
end

local function add(id, art, ...)
    art.id = id
    byID[id] = art
    byKey["inst:" .. id] = art
    byKey[tostring(id)] = art
    for i = 1, select("#", ...) do
        local raw = select(i, ...)
        byRawName[raw] = art
        byName[normalize(raw)] = art
    end
end

-- Original achievement art when available. Model portraits are only requested
-- for dungeons without their own achievement texture in client 1.60.1.71427.
add(33, { zone = "shadowfang-keep", icon = 254646 }, "Shadowfang Keep", "Burg Schattenfang", "그림자송곳니 성채")
add(34, { zone = "stockade", icon = 236404 }, "The Stockade", "Stormwind Stockade", "Das Verlies", "스톰윈드 지하감옥")
add(36, { zone = "deadmines", icon = 236409 }, "The Deadmines", "Deadmines", "Die Todesminen", "죽음의 폐광")
add(43, { zone = "wailing-caverns", icon = 236425 }, "Wailing Caverns", "Die Höhlen des Wehklagens", "통곡의 동굴")
add(47, { zone = "razorfen-kraul", icon = 236405 }, "Razorfen Kraul", "Kral der Klingenhauer", "가시덩굴 우리")
add(48, { zone = "blackfathom-deeps", icon = 236403 }, "Blackfathom Deeps", "Tiefschwarze Grotte", "검은심연 나락")
add(70, { zone = "uldaman", icon = 236401 }, "Uldaman", "울다만")
add(90, { zone = "gnomeregan", icon = 236424 }, "Gnomeregan", "놈리건")
add(109, { zone = "sunken-temple", icon = 236434 }, "The Temple of Atal'Hakkar", "Sunken Temple", "Der Tempel von Atal'Hakkar", "Versunkener Tempel", "아탈학카르 신전")
add(129, { zone = "razorfen-downs", icon = 236400 }, "Razorfen Downs", "Hügel der Klingenhauer", "가시덩굴 구릉")
add(189, { zone = "scarlet-monastery", portrait = 2043 }, "Scarlet Monastery", "Das Scharlachrote Kloster", "Scharlachrotes Kloster", "붉은십자군 수도원")
add(209, { zone = "zul-farrak", icon = 236406 }, "Zul'Farrak", "줄파락")
add(229, { zone = "blackrock-spire", icon = 254648 }, "Blackrock Spire", "Schwarzfelsspitze", "Lower Blackrock Spire", "Upper Blackrock Spire",
    "Untere Schwarzfelsspitze", "Obere Schwarzfelsspitze", "검은바위 첨탑")
add(230, { zone = "blackrock-depths", icon = 236410 }, "Blackrock Depths", "Schwarzfelstiefen", "검은바위 나락")
add(289, { zone = "scholomance", portrait = 11070 }, "Scholomance", "스칼로맨스")
add(329, { zone = "stratholme", portrait = 10729 }, "Stratholme", "스트라솔름")
add(349, { zone = "maraudon", icon = 236432 }, "Maraudon", "마라우돈")
add(389, { zone = "ragefire-chasm", portrait = 7970 }, "Ragefire Chasm", "Der Flammenschlund", "Flammenschlund", "성난불길 협곡")
add(429, { zone = "dire-maul", portrait = 11583 }, "Dire Maul", "Düsterbruch", "혈투의 전장")

-- Forever dungeons. The second image for a live model is a fallback, never
-- another model request. No client lookup or journal addon is needed at login.
add(2959, { icon = 237509, portrait = 130061 }, "City of Dalaran", "Dalaran", "Stadt Dalaran")
add(2970, { icon = 135861, portrait = 142286 }, "The Drowned City", "Drowned City", "Die Versunkene Stadt", "Versunkene Stadt")
add(2974, { zone = "blackmaw-hold", portrait = 130436 }, "Blackmaw Hold", "The Blackmaw Hold", "Die Schwarzschlundfeste", "Schwarzschlundfeste")
add(2994, { icon = 134237, portrait = 140092 }, "Alcaz Prison", "Gefängnis von Alcaz")
add(2998, { icon = 134708, portrait = 144224 }, "Excavation Site: Wetlands", "Excavation Site", "Ausgrabungsstätte: Sumpfland")
add(2999, { icon = 136187, portrait = 144175 }, "Ruins of Lordaeron", "Ruinen von Lordaeron")
add(3001, { zone = "shapers-terrace", portrait = 143832 }, "The Shaper's Terrace", "Shaper's Terrace", "Die Terrasse des Formers", "Terrasse des Formers")
add(3039, { icon = 132400, portrait = 141218 }, "Krol'dok Stronghold", "Krol'dok", "Feste Krol'dok")
add(3065, { icon = 133038, portrait = 142837 }, "Hall of Thanes", "Halle der Thanen")

-- Raids. Keep the two Ahn'Qiraj instances distinct. The Forever Hyjal raid
-- is 2981, while open-world Mount Hyjal never counts as a raid.
add(249, { zone = "onyxia", icon = 254650 }, "Onyxia's Lair", "Onyxias Hort", "오닉시아의 둥지")
add(309, { zone = "zul-gurub", icon = 236413 }, "Zul'Gurub", "줄구룹")
add(409, { zone = "molten-core", icon = 254652 }, "Molten Core", "Geschmolzener Kern", "화산 심장부")
add(469, { zone = "blackwing-lair", icon = 254649 }, "Blackwing Lair", "Pechschwingenhort", "검은날개 둥지")
add(509, { zone = "ahn-qiraj", icon = 236428 }, "Ruins of Ahn'Qiraj", "Ruinen von Ahn'Qiraj", "안퀴라즈 폐허")
add(531, { zone = "ahn-qiraj", icon = 236407 }, "Temple of Ahn'Qiraj", "Ahn'Qiraj", "Tempel von Ahn'Qiraj", "안퀴라즈 사원")
add(533, { zone = "naxxramas", icon = 254094 }, "Naxxramas", "낙스라마스")
add(2981, { zone = "hyjal-summit" }, "Hyjal Summit", "Mount Hyjal", "Hyjalgipfel", "Gipfel des Hyjal", "Berg Hyjal", "Hyjal", "하이잘 정상")
add(3052, { zone = "barrow-deeps" }, "The Barrow Deeps", "Barrow Deeps", "Die Barrow Deeps")

-- Short display names only. Keys, history and tooltips keep the original.
local shortRunNames = {
    ["Die Höhlen des Wehklagens"] = "Höhlen des Wehklagens",
    ["Die Schwarzschlundfeste"] = "Schwarzschlundfeste",
    ["Der Tempel von Atal'Hakkar"] = "Versunkener Tempel",
    ["The Temple of Atal'Hakkar"] = "Sunken Temple",
    ["Excavation Site: Wetlands"] = "Excavation Site",
    ["Ausgrabungsstätte: Sumpfland"] = "Ausgrabungsstätte",
}

function Instances.ShortName(name)
    return shortRunNames[name] or name
end

function Instances.Find(name, key)
    if ns.PlainNum(key) then
        local hit = byID[key]
        if hit then return hit end
    elseif ns.PlainStr(key) then
        local hit = byKey[key]
        if hit then return hit end
        if key:byte(1) == 119 and key:sub(1, 6) == "world:" then return end
        local id = tonumber(key) or tonumber((key:match("^inst:(%d+)$")))
        if id then
            hit = byID[id]
            if hit then return hit end
        end
    end
    if ns.PlainStr(name) then
        local raw = byRawName[name]
        if raw then return raw end
        local norm = normalize(name)
        return norm and byName[norm] or nil
    end
end

function Instances.ID(name)
    if not ns.PlainStr(name) then return 0 end
    local art = byRawName[name]
    if not art then
        local norm = normalize(name)
        art = norm and byName[norm] or nil
    end
    return art and art.id or 0
end

Instances.NormalizedName = normalize
