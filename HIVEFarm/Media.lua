-- Media.lua: OFL 1.1 Inter typography (crisp on WoW UI scales — never Expressway),
-- chosen 2C brand logo (128x128 TGA), 64x64 vector UI icons and obsidian sheen.
local _, ns = ...

local Media = {}
ns.Media = Media

local BASE = "Interface\\AddOns\\HIVEFarm\\Media\\"
Media.FONT_BODY   = BASE .. "Fonts\\Inter-Regular.ttf"
Media.FONT_STRONG = BASE .. "Fonts\\Inter-SemiBold.ttf"
Media.FONT_NUM    = BASE .. "Fonts\\Inter-SemiBold.ttf"

Media.ICON = BASE .. "Brand\\icon"
Media.ICON_ROUND = BASE .. "Brand\\icon-round"
Media.ICON_FRAMELESS = BASE .. "Brand\\icon-frameless"
Media.CHAT_ICON = BASE .. "Brand\\icon-64"
Media.WORDMARK = BASE .. "Brand\\wordmark"
Media.WORDMARK_COORDS = { 0, 153 / 256, 0, 36 / 64 }
Media.WORDMARK_RATIO = 153 / 36
Media.SHEEN = BASE .. "Shapes\\sheen"
Media.CIRCLE = BASE .. "Shapes\\circle"
Media.RING = BASE .. "Shapes\\ring"

-- Full-color WoW Classic/Forever fallback icons for inventory action buttons (never TRILINEAR)
Media.ICON_MERCHANT = "Interface\\Icons\\INV_Misc_Coin_01"
Media.ICON_OPEN = "Interface\\Icons\\INV_Box_01"
Media.ICON_JUNK = "Interface\\Icons\\INV_Misc_Bag_08"

local iconCache = {}
function Media.Icon(name)
    if not name then return nil end
    local path = iconCache[name]
    if not path then
        path = BASE .. "Icons\\" .. name
        iconCache[name] = path
    end
    return path
end

-- Crisp minification for HIVEFarm's own TGA textures only: 64px icons / 128px logo are drawn at
-- 12-28 UI units, so sample from mipmaps (TRILINEAR) instead of 4-texel bilinear taps.
-- NEVER pass TRILINEAR/CLAMP to Blizzard FileData IDs or Interface\Icons\ BLPs: in WoW Forever
-- 1.60.1 build 71346, async BLP loading (Disk Queue 0) can ACCESS_VIOLATION on numeric FileData IDs
-- when forced into TRILINEAR mode.
local ZONES_PREFIX = BASE .. "Zones\\"

function Media.SetTex(tex, path)
    if not tex or not tex.SetTexture then return end
    if type(path) == "string" and path:sub(1, #BASE) == BASE and path:sub(1, #ZONES_PREFIX) ~= ZONES_PREFIX then
        local ok = pcall(tex.SetTexture, tex, path, nil, nil, "TRILINEAR")
        if ok then return end
    end
    tex:SetTexture(path)
end

function Media.SetIcon(tex, name)
    Media.SetTex(tex, Media.Icon(name))
end

-- Hand-painted 64x64 Endboss portraits (Media\Zones\<slug>.tga) for all Classic & Forever
-- dungeons and raids (EN + deDE), plus Blizzard built-in icons for open-world farm zones.
local ICON_PREFIX = "Interface\\Icons\\"
local ZONE_BOSS = {
    -- Dungeons
    ["stratholme"] = "stratholme",
    ["dire maul"] = "dire-maul",
    ["düsterbruch"] = "dire-maul",
    ["scholomance"] = "scholomance",
    ["blackrock depths"] = "blackrock-depths",
    ["schwarzfelstiefen"] = "blackrock-depths",
    ["blackrock spire"] = "blackrock-spire",
    ["schwarzfelsspitze"] = "blackrock-spire",
    ["lower blackrock spire"] = "blackrock-spire",
    ["upper blackrock spire"] = "blackrock-spire",
    ["untere schwarzfelsspitze"] = "blackrock-spire",
    ["obere schwarzfelsspitze"] = "blackrock-spire",
    ["maraudon"] = "maraudon",
    ["zul'farrak"] = "zul-farrak",
    ["scarlet monastery"] = "scarlet-monastery",
    ["das scharlachrote kloster"] = "scarlet-monastery",
    ["sunken temple"] = "sunken-temple",
    ["the temple of atal'hakkar"] = "sunken-temple",
    ["der tempel von atal'hakkar"] = "sunken-temple",
    ["versunkener tempel"] = "sunken-temple",
    ["uldaman"] = "uldaman",
    ["razorfen downs"] = "razorfen-downs",
    ["hügel der klingenhauer"] = "razorfen-downs",
    ["razorfen kraul"] = "razorfen-kraul",
    ["kral der klingenhauer"] = "razorfen-kraul",
    ["gnomeregan"] = "gnomeregan",
    ["the stockade"] = "stockade",
    ["stormwind stockade"] = "stockade",
    ["das verlies"] = "stockade",
    ["blackfathom deeps"] = "blackfathom-deeps",
    ["tiefschwarze grotte"] = "blackfathom-deeps",
    ["shadowfang keep"] = "shadowfang-keep",
    ["burg schattenfang"] = "shadowfang-keep",
    ["the deadmines"] = "deadmines",
    ["deadmines"] = "deadmines",
    ["die todesminen"] = "deadmines",
    ["wailing caverns"] = "wailing-caverns",
    ["die höhlen des wehklagens"] = "wailing-caverns",
    ["ragefire chasm"] = "ragefire-chasm",
    ["der flammenschlund"] = "ragefire-chasm",
    ["blackmaw hold"] = "blackmaw-hold",
    ["the shaper's terrace"] = "shapers-terrace",
    ["shaper's terrace"] = "shapers-terrace",
    -- Raids
    ["molten core"] = "molten-core",
    ["geschmolzener kern"] = "molten-core",
    ["onyxia's lair"] = "onyxia",
    ["onyxias hort"] = "onyxia",
    ["blackwing lair"] = "blackwing-lair",
    ["pechschwingenhort"] = "blackwing-lair",
    ["zul'gurub"] = "zul-gurub",
    ["ruins of ahn'qiraj"] = "ahn-qiraj",
    ["ruinen von ahn'qiraj"] = "ahn-qiraj",
    ["temple of ahn'qiraj"] = "ahn-qiraj",
    ["tempel von ahn'qiraj"] = "ahn-qiraj",
    ["ahn'qiraj"] = "ahn-qiraj",
    ["naxxramas"] = "naxxramas",
}

local ZONE_ICONS = {
    -- Open-World Farm Zones
    ["winterspring"] = "Spell_Frost_FrostNova",
    ["winterquell"] = "Spell_Frost_FrostNova",
    ["eastern plaguelands"] = "Spell_Shadow_PlagueCloud",
    ["östliche pestländer"] = "Spell_Shadow_PlagueCloud",
    ["western plaguelands"] = "INV_Misc_Herb_PlagueBloom",
    ["westliche pestländer"] = "INV_Misc_Herb_PlagueBloom",
    ["silithus"] = "Spell_Nature_InsectSwarm",
    ["felwood"] = "INV_Misc_Herb_08",
    ["teufelswald"] = "INV_Misc_Herb_08",
    ["burning steppes"] = "INV_Ore_Thorium_02",
    ["brennende steppe"] = "INV_Ore_Thorium_02",
    ["searing gorge"] = "INV_Ingot_07",
    ["sengende schlucht"] = "INV_Ingot_07",
    ["blasted lands"] = "INV_Misc_Gem_Bloodstone_02",
    ["verwüstete lande"] = "INV_Misc_Gem_Bloodstone_02",
    ["un'goro crater"] = "Ability_Hunter_Pet_Raptor",
    ["krater von un'goro"] = "Ability_Hunter_Pet_Raptor",
    ["azshara"] = "INV_Misc_Herb_17",
    ["tanaris"] = "INV_Misc_Dust_02",
    ["feralas"] = "INV_Misc_Herb_14",
    ["deadwind pass"] = "Spell_Shadow_Charm",
    ["gebirgspass der totenwinde"] = "Spell_Shadow_Charm",
    ["swamp of sorrows"] = "Spell_Nature_Acid_01",
    ["sümpfe des elends"] = "Spell_Nature_Acid_01",
    ["badlands"] = "INV_Stone_10",
    ["ödland"] = "INV_Stone_10",
    ["the hinterlands"] = "INV_Feather_05",
    ["hinterlands"] = "INV_Feather_05",
    ["hinterland"] = "INV_Feather_05",
    ["stranglethorn vale"] = "Ability_Mount_JungleTiger",
    ["schlingendorntal"] = "Ability_Mount_JungleTiger",
    ["arathi highlands"] = "Spell_Nature_Cyclone",
    ["arathihochland"] = "Spell_Nature_Cyclone",
    ["dustwallow marsh"] = "INV_Misc_MonsterScales_15",
    ["düstermarschen"] = "INV_Misc_MonsterScales_15",
    ["desolace"] = "Spell_Shadow_Contagion",
    ["thousand needles"] = "INV_Stone_06",
    ["tausend nadeln"] = "INV_Stone_06",
    ["alterac mountains"] = "Spell_Frost_IceStorm",
    ["alteracgebirge"] = "Spell_Frost_IceStorm",
    ["hillsbrad foothills"] = "INV_Misc_Herb_03",
    ["vorgebirge des hügellands"] = "INV_Misc_Herb_03",
}

local function normZoneName(name)
    if not ns.PlainStr(name) or name == "" then return nil end
    local s = name:match("^%s*(.-)%s*$")
    if s == "" then return nil end
    return s:gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü"):lower()
end

function Media.ZoneIcon(name)
    local key = normZoneName(name)
    if not key then return nil end
    local boss = ZONE_BOSS[key]
    if boss then return ZONES_PREFIX .. boss end
    local tex = ZONE_ICONS[key]
    if not tex then return nil end
    return ICON_PREFIX .. tex
end

-- style: "body" (default) | "strong" | "num" | "caps"
function Media.SetFont(fs, size, style, flags)
    if not fs or not fs.SetFont then return end
    local sz = math.max(12, size or 13)
    local face = Media.FONT_BODY
    if style == true or style == "num" or style == "strong" or style == "caps" then
        face = Media.FONT_STRONG
    end
    local ok = pcall(fs.SetFont, fs, face, sz, flags or "")
    if not ok then
        local fallback = _G.GameFontNormal and _G.GameFontNormal:GetFont()
        if fallback then pcall(fs.SetFont, fs, fallback, sz, flags or "") end
    end
end
