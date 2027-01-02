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
add(33, { icon = 254646 }, "Shadowfang Keep", "Burg Schattenfang", "그림자송곳니 성채")
add(34, { icon = 236404 }, "The Stockade", "Stormwind Stockade", "Das Verlies", "스톰윈드 지하감옥")
add(36, { icon = 236409 }, "The Deadmines", "Deadmines", "Die Todesminen", "죽음의 폐광")
add(43, { icon = 236425 }, "Wailing Caverns", "Die Höhlen des Wehklagens", "통곡의 동굴")
add(47, { icon = 236405 }, "Razorfen Kraul", "Kral der Klingenhauer", "가시덩굴 우리")
add(48, { icon = 236403 }, "Blackfathom Deeps", "Tiefschwarze Grotte", "검은심연 나락")
add(70, { icon = 236401 }, "Uldaman", "울다만")
add(90, { icon = 236424 }, "Gnomeregan", "놈리건")
add(109, { icon = 236434 }, "The Temple of Atal'Hakkar", "Sunken Temple", "Der Tempel von Atal'Hakkar", "Versunkener Tempel", "아탈학카르 신전")
add(129, { icon = 236400 }, "Razorfen Downs", "Hügel der Klingenhauer", "가시덩굴 구릉")
add(189, { icon = 135924, portrait = 2043 }, "Scarlet Monastery", "Das Scharlachrote Kloster", "Scharlachrotes Kloster", "붉은십자군 수도원")
add(209, { icon = 236406 }, "Zul'Farrak", "줄파락")
add(229, { icon = 254648 }, "Blackrock Spire", "Schwarzfelsspitze", "Lower Blackrock Spire", "Upper Blackrock Spire",
    "Untere Schwarzfelsspitze", "Obere Schwarzfelsspitze", "검은바위 첨탑")
add(230, { icon = 236410 }, "Blackrock Depths", "Schwarzfelstiefen", "검은바위 나락")
add(289, { icon = 133728, portrait = 11070 }, "Scholomance", "스칼로맨스")
add(329, { zone = "stratholme", portrait = 10729 }, "Stratholme", "스트라솔름")
add(349, { icon = 236432 }, "Maraudon", "마라우돈")
add(389, { icon = 135808, portrait = 7970 }, "Ragefire Chasm", "Der Flammenschlund", "Flammenschlund", "성난불길 협곡")
add(429, { icon = 132767, portrait = 11583 }, "Dire Maul", "Düsterbruch", "혈투의 전장")

-- Forever dungeons. The second image for a live model is a fallback, never
-- another model request. No client lookup or journal addon is needed at login.
add(2959, { icon = 237509, portrait = 130061 }, "City of Dalaran", "Dalaran", "Stadt Dalaran", "달라란")
add(2970, { icon = 135861, portrait = 142286 }, "The Drowned City", "Drowned City", "Die Versunkene Stadt", "Versunkene Stadt", "가라앉은 도시")
add(2974, { zone = "blackmaw-hold", portrait = 130436 }, "Blackmaw Hold", "The Blackmaw Hold", "Die Schwarzschlundfeste", "Schwarzschlundfeste", "검은아귀 요새")
add(2994, { icon = 134237, portrait = 140092 }, "Alcaz Prison", "Gefängnis von Alcaz", "알카즈 감옥")
add(2998, { icon = 134708, portrait = 144224 }, "Excavation Site: Wetlands", "Excavation Site", "Ausgrabungsstätte: Sumpfland", "발굴 현장: 저습지")
add(2999, { icon = 136187, portrait = 144175 }, "Ruins of Lordaeron", "Ruinen von Lordaeron", "로데론의 폐허")
add(3001, { icon = 134419, portrait = 143832 }, "The Shaper's Terrace", "Shaper's Terrace", "Die Terrasse des Formers", "Terrasse des Formers", "구체자의 정원")
add(3039, { icon = 132400, portrait = 141218 }, "Krol'dok Stronghold", "Krol'dok", "Feste Krol'dok", "크롤도크 보루")
add(3065, { icon = 133038, portrait = 142837 }, "Hall of Thanes", "Halle der Thanen", "영주의 전당")

-- Raids. Keep the two Ahn'Qiraj instances distinct. The Forever Hyjal raid
-- is 2981, while open-world Mount Hyjal never counts as a raid.
add(249, { zone = "onyxia", icon = 254650 }, "Onyxia's Lair", "Onyxias Hort", "오닉시아의 둥지")
add(309, { icon = 236413 }, "Zul'Gurub", "줄구룹")
add(409, { icon = 254652 }, "Molten Core", "Geschmolzener Kern", "화산 심장부")
add(469, { icon = 254649 }, "Blackwing Lair", "Pechschwingenhort", "검은날개 둥지")
add(509, { icon = 236428 }, "Ruins of Ahn'Qiraj", "Ruinen von Ahn'Qiraj", "안퀴라즈 폐허")
add(531, { icon = 236407 }, "Temple of Ahn'Qiraj", "Ahn'Qiraj", "Tempel von Ahn'Qiraj", "안퀴라즈 사원")
add(533, { icon = 254094 }, "Naxxramas", "낙스라마스")
add(2981, { zone = "hyjal-summit" }, "Hyjal Summit", "Mount Hyjal", "Hyjalgipfel", "Gipfel des Hyjal", "Berg Hyjal", "Hyjal", "하이잘 정상")
add(3052, { zone = "barrow-deeps" }, "The Barrow Deeps", "Barrow Deeps", "Die Barrow Deeps", "지하굴")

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

-- Exact-name commands for a live rare elite when the client can only draw
-- its name. These spellings never trigger alerts or locate spawns.
local locale = GetLocale()
local function localized(en, de, ko)
    if locale == "deDE" then return de end
    if locale == "koKR" then return ko end
    return en
end

local rareTargets = {
    [33] = {
        [21] = {
            localized("Gefell", "Gefell", "게펠"),
            localized("Gemela", "Gemela", "게멜라"),
        },
        [22] = {
            localized("Gefell", "Gefell", "게펠"),
            localized("Gemela", "Gemela", "게멜라"),
        },
        [25] = { localized("Deathsworn Captain", "Todeshöriger Captain", "죽음의 경비대장") },
    },
    [34] = {
        localized("Bruegal Ironknuckle", "Bruegal Eisenfaust", "브루갈 아이언너클"),
    },
    [36] = {
        localized("Miner Johnson", "Minenarbeiter Johnson", "광부 존슨"),
    },
    [43] = {
        localized("Deviate Faerie Dragon", "Deviatfeendrache", "돌연변이 요정용"),
    },
    [47] = {
        localized("Blind Hunter", "Blinder Jäger", "눈먼사냥꾼"),
        localized("Earthcaller Halmgar", "Erdenrufer Halmgar", "대지의주술사 함가르"),
    },
    [90] = {
        localized("Dark Iron Ambassador", "Botschafter der Dunkeleisenzwerge", "검은무쇠 사절"),
    },
    [189] = {
        localized("Fallen Champion", "Gestürzter Held", "타락한 용사"),
        localized("Ironspine", "Eisenrücken", "무쇠해골"),
        localized("Azshir the Sleepless", "Azshir der Schlaflose", "잠들지 않는 아즈쉬르"),
    },
    [209] = {
        localized("Sandarr Dunereaver", "Sandarr der Wüstenräuber", "산다르 듄리버"),
        localized("Dustwraith", "Karaburan", "더스트레이스"),
        localized("Zerillis", "Zerillis", "제릴리스"),
    },
    [229] = {
        [56] = { localized("Burning Felguard", "Brennende Teufelswache", "불타는 지옥수호병") },
        [57] = {
            localized("Burning Felguard", "Brennende Teufelswache", "불타는 지옥수호병"),
            localized("Spirestone Butcher", "Metzger der Felsspitzoger", "뾰족바위일족 학살자"),
        },
        [58] = {
            localized("Spirestone Lord Magus", "Maguslord der Felsspitzoger", "뾰족바위일족 마법사장"),
            localized("Spirestone Battle Lord", "Kampflord der Felsspitzoger", "뾰족바위일족 전투대장"),
        },
        [59] = {
            localized("Bannok Grimaxe", "Bannok Grimmaxt", "반노크 그림액스"),
            localized("Ghok Bashguud", "Ghok Haudrauf", "고크 배시구드"),
            localized("Jed Runewatcher", "Jed Runenblick", "제드 룬와처"),
        },
        [60] = {
            localized("Crystal Fang", "Kristallfangzahn", "수정 맹독거미"),
            localized("Urok Doomhowl", "Urok Schreckensbote", "우로크 둠하울"),
        },
    },
    [230] = {
        localized("Panzor the Invincible", "Panzor der Unbesiegbare", "무적의 판저"),
    },
    [329] = {
        [57] = { localized("Hearthsinger Forresten", "Herdsinger Forresten", "하스싱어 포레스턴") },
        [58] = {
            localized("Skul", "Skul", "스컬"),
            localized("Timmy the Cruel", "Timmy der Grausame", "잔혹한 티미"),
        },
        [60] = { localized("Stonespine", "Steinbuckel", "뾰족바위") },
    },
    [349] = {
        localized("Meshlok the Harvester", "Meshlok der Ernter", "정원사 메슬로크"),
    },
    [2959] = {
        localized("Lyn the Ignored", "Lyn der Ignorierte", "외면받는 린"),
    },
    [2970] = {
        localized("Gill", "Gill", "길"),
        localized("Umbra", "Umbra", "움브라"),
        localized("\"Pyromancer\" Braxton", "\"Pyromant\" Braxton", "\"화염술사\" 브랙스턴"),
    },
    [2974] = {
        localized("Mopes", "Miesepeter", "모페스"),
        localized("Tunnelweb Matriarch", "Tunnelnetzmatriarchin", "땅굴그물 어미"),
        localized("Moontouched Wanderer", "Mondbestrahlter Wanderer", "달빛에 물든 방랑자"),
        localized("Gortek the Apprentice", "Gortek der Lehrling", "수습생 고르텍"),
        localized("Sabella No-Eyes", "Sabella Ohne-Augen", "눈 없는 사벨라"),
    },
    [2999] = {
        localized("Lordaeron Captain", "Hauptmann von Lordaeron", "로데론 부대장"),
    },
    [3001] = {
        localized("King Op", "König Op", "왕 오프"),
    },
    [3039] = {
        localized("Kroog", "Kroog", "크루그"),
    },
}

function Instances.RareTargets(id, level)
    if locale ~= "enUS" and locale ~= "enGB" and locale ~= "deDE" and locale ~= "koKR" then return end
    local names = rareTargets[id]
    if not names or names[1] then return names end
    if ns.PlainNum(level) then return names[level] end
end
