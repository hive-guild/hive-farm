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
Media.WORDMARK = BASE .. "Brand\\wordmark"
Media.WORDMARK_COORDS = { 0, 153 / 256, 0, 36 / 64 }
Media.WORDMARK_RATIO = 153 / 36
Media.SHEEN = BASE .. "Shapes\\sheen"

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
function Media.SetTex(tex, path)
    if not tex or not tex.SetTexture then return end
    if type(path) == "string" and path:sub(1, #BASE) == BASE then
        local ok = pcall(tex.SetTexture, tex, path, nil, nil, "TRILINEAR")
        if ok then return end
    end
    tex:SetTexture(path)
end

function Media.SetIcon(tex, name)
    Media.SetTex(tex, Media.Icon(name))
end

-- Iconic WoW Classic / Forever built-in textures for dungeons, raids & major farm zones (EN + deDE).
-- Unknown zones fall back to the crisp dungeon/world vector icon in Window.lua.
local ICON_PREFIX = "Interface\\Icons\\"
local ZONE_ICONS = {
    -- Dungeons
    ["stratholme"] = "Spell_Fire_Fire",
    ["dire maul"] = "INV_Crown_01",
    ["düsterbruch"] = "INV_Crown_01",
    ["scholomance"] = "INV_Misc_Bone_Skull_02",
    ["blackrock depths"] = "Spell_Fire_LavaSpawn",
    ["schwarzfelstiefen"] = "Spell_Fire_LavaSpawn",
    ["blackrock spire"] = "INV_Misc_Head_Dragon_01",
    ["schwarzfelsspitze"] = "INV_Misc_Head_Dragon_01",
    ["lower blackrock spire"] = "INV_Misc_Head_Dragon_01",
    ["upper blackrock spire"] = "INV_Misc_Head_Dragon_01",
    ["maraudon"] = "INV_Misc_Flower_02",
    ["zul'farrak"] = "INV_Misc_Head_Troll_01",
    ["scarlet monastery"] = "INV_Helmet_52",
    ["das scharlachrote kloster"] = "INV_Helmet_52",
    ["sunken temple"] = "INV_Misc_Head_Dragon_Green",
    ["the temple of atal'hakkar"] = "INV_Misc_Head_Dragon_Green",
    ["der tempel von atal'hakkar"] = "INV_Misc_Head_Dragon_Green",
    ["versunkener tempel"] = "INV_Misc_Head_Dragon_Green",
    ["uldaman"] = "INV_Pick_02",
    ["razorfen downs"] = "Spell_Shadow_RaiseDead",
    ["hügel der klingenhauer"] = "Spell_Shadow_RaiseDead",
    ["razorfen kraul"] = "Ability_Hunter_Pet_Boar",
    ["kral der klingenhauer"] = "Ability_Hunter_Pet_Boar",
    ["gnomeregan"] = "INV_Misc_Gear_01",
    ["the stockade"] = "INV_Misc_Key_03",
    ["stormwind stockade"] = "INV_Misc_Key_03",
    ["das verlies"] = "INV_Misc_Key_03",
    ["blackfathom deeps"] = "Spell_Frost_SummonWaterElemental_2",
    ["tiefschwarze grotte"] = "Spell_Frost_SummonWaterElemental_2",
    ["shadowfang keep"] = "Ability_Mount_BlackDireWolf",
    ["burg schattenfang"] = "Ability_Mount_BlackDireWolf",
    ["the deadmines"] = "INV_Misc_Bandana_03",
    ["deadmines"] = "INV_Misc_Bandana_03",
    ["die todesminen"] = "INV_Misc_Bandana_03",
    ["wailing caverns"] = "Ability_Hunter_Pet_WindSerpent",
    ["die höhlen des wehklagens"] = "Ability_Hunter_Pet_WindSerpent",
    ["ragefire chasm"] = "Spell_Fire_Volcano",
    ["der flammenschlund"] = "Spell_Fire_Volcano",
    ["blackmaw hold"] = "INV_Misc_Head_Dragon_Black",
    ["the shaper's terrace"] = "INV_Misc_Gem_Bloodstone_02",
    -- Raids
    ["molten core"] = "Spell_Fire_Volcano",
    ["geschmolzener kern"] = "Spell_Fire_Volcano",
    ["onyxia's lair"] = "INV_Misc_Head_Dragon_Black",
    ["onyxias hort"] = "INV_Misc_Head_Dragon_Black",
    ["blackwing lair"] = "INV_Misc_Head_Dragon_Red",
    ["pechschwingenhort"] = "INV_Misc_Head_Dragon_Red",
    ["zul'gurub"] = "INV_Misc_Coin_17",
    ["ruins of ahn'qiraj"] = "INV_Misc_AhnQirajTrinket_01",
    ["ruinen von ahn'qiraj"] = "INV_Misc_AhnQirajTrinket_01",
    ["temple of ahn'qiraj"] = "INV_Misc_AhnQirajTrinket_01",
    ["tempel von ahn'qiraj"] = "INV_Misc_AhnQirajTrinket_01",
    ["ahn'qiraj"] = "INV_Misc_AhnQirajTrinket_01",
    ["naxxramas"] = "Spell_Shadow_DeathAndDecay",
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
