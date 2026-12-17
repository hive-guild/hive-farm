-- Media.lua: OFL 1.1 Inter typography (crisp on WoW UI scales — never Expressway),
-- chosen 2C brand logo (128x128 TGA), 64x64 vector UI icons and obsidian sheen.
local _, ns = ...

local Media = {}
ns.Media = Media

local BASE = "Interface\\AddOns\\HIVEFarm\\Media\\"
Media.FONT_BODY   = BASE .. "Fonts\\Inter-Regular.ttf"
Media.FONT_STRONG = BASE .. "Fonts\\Inter-SemiBold.ttf"

Media.ICON = BASE .. "Brand\\icon"
Media.ICON_ROUND = BASE .. "Brand\\icon-round"
Media.ICON_FRAMELESS = BASE .. "Brand\\icon-frameless"
Media.CHAT_ICON = BASE .. "Brand\\icon-64"
Media.HEADER = BASE .. "Brand\\header"
Media.WORDMARK = BASE .. "Brand\\wordmark"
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
        local ok, applied = pcall(tex.SetTexture, tex, path, nil, nil, "TRILINEAR")
        if ok and applied ~= false then return applied end
    end
    return tex:SetTexture(path)
end

function Media.SetIcon(tex, name)
    Media.SetTex(tex, Media.Icon(name))
end

-- Native texel rectangles in the small header atlas (see build_header).
-- Larger UI scales use the original high-resolution artwork.
local function smallRect(tex, x, y, w, h)
    if Media.SetTex(tex, Media.HEADER) == false then return false end
    tex:SetTexCoord(x / 128, (x + w) / 128, y / 128, (y + h) / 128)
    return true
end

function Media.SetHeader(parent, icon, title, mode, floating)
    local scale = 1 / ns.UI.Pixel(parent)
    local size = mode == "micro" and 20 or 26
    local pixels = size * scale
    local x, y, side
    if pixels < 23 then
        x, y, side = floating and 86 or 62, 1, 20
    elseif pixels < 28 then
        x, y, side = floating and 32 or 2, 1, 26
    elseif pixels < 35 then
        x, y, side = floating and 78 or 44, 73, 30
    else
        x, y, side = floating and 2 or 74, floating and 66 or 30, 39
    end
    icon:SetSize(size, size)
    if pixels > 46 or not smallRect(icon, x, y, side, side) then
        Media.SetTex(icon, floating and Media.ICON_FRAMELESS or Media.ICON)
        icon:SetTexCoord(0, 1, 0, 1)
    end
    if not title then return end
    local large = mode == "window"
    local w, h = large and 68 or 60, large and 16 or 14
    title:SetSize(w, h)
    local width = w * scale
    local sourceW, top, sourceH
    if width < 64 then
        sourceW, top, sourceH = 60, 30, 14
    elseif width < 79 then
        sourceW, top, sourceH = 68, 47, 16
    else
        sourceW, top, sourceH = 90, 107, 21
    end
    if width > 110 or not smallRect(title, 2, top, sourceW, sourceH) then
        Media.SetTex(title, Media.WORDMARK)
        title:SetTexCoord(0, 153 / 256, 0, 36 / 64)
    end
end

local ICON_PREFIX = "Interface\\Icons\\"
local ZONE_ICONS = {
    -- Open-World Farm Zones
    ["mount hyjal"] = "Achievement_Zone_Mount Hyjal",
    ["hyjal"] = "Achievement_Zone_Mount Hyjal",
    ["berg hyjal"] = "Achievement_Zone_Mount Hyjal",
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

local function staticIcon(art, name)
    if art then return art.icon or ZONES_PREFIX .. art.zone end
    local tex = ZONE_ICONS[ns.Instances.NormalizedName(name)]
    if tex then return ICON_PREFIX .. tex end
end

-- Chat and tooltips require a file path/ID, not a live portrait.
function Media.ZoneIcon(name, key)
    return staticIcon(ns.Instances.Find(name, key), name)
end

local function showPortrait(tex, displayID)
    if type(_G.SetPortraitTextureFromCreatureDisplayID) ~= "function" then return false end
    Media.SetTex(tex, nil)
    if not pcall(_G.SetPortraitTextureFromCreatureDisplayID, tex, displayID) then return false end
    local path = tex:GetTexture()
    return ns.Plain(path) and path ~= 0 and path ~= ""
end

-- Dedicated zone textures only. Never render a creature again on a clock tick.
-- An unavailable portrait or local file falls back to a static image, then
-- the caller's vector icon. These textures never receive a filter override.
function Media.SetZone(tex, name, key)
    if tex._farmZone ~= nil and tex._farmZoneName == name and tex._farmZoneKey == key then
        return true
    end
    local art = ns.Instances.Find(name, key)
    local token = art or (ns.PlainStr(name) and name)
    if token and tex._farmZone == token then
        tex._farmZoneName, tex._farmZoneKey = name, key
        return true
    end
    tex._farmZone, tex._farmZoneName, tex._farmZoneKey = nil, nil, nil
    if art and art.portrait and showPortrait(tex, art.portrait) then
        tex._farmZone, tex._farmZoneName, tex._farmZoneKey = token, name, key
        return true
    end
    local path = staticIcon(art, name)
    if not path then return false end
    if Media.SetTex(tex, path) == false then
        if not art or not art.icon or not art.zone or Media.SetTex(tex, ZONES_PREFIX .. art.zone) == false then return false end
    end
    tex._farmZone, tex._farmZoneName, tex._farmZoneKey = token, name, key
    return true
end

-- style: "body" (default) | "strong" | "num" | "caps"
function Media.SetFont(fs, size, style, flags)
    if not fs or not fs.SetFont then return end
    local sz = math.max(12, size or 13)
    local face = Media.FONT_BODY
    if style == true or style == "num" or style == "strong" or style == "caps" then
        face = Media.FONT_STRONG
    end
    local ok, applied = pcall(fs.SetFont, fs, face, sz, flags or "")
    if not ok or applied == false then
        local fallback = _G.GameFontNormal and _G.GameFontNormal:GetFont()
        if fallback then pcall(fs.SetFont, fs, fallback, sz, flags or "") end
    end
end
