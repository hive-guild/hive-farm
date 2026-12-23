-- Media.lua: the HIVE window faces (OFL 1.1: Inter, Big Shoulders, Barlow; never Expressway),
-- the family mark (horse with a money sack), 64x64 vector UI icons and obsidian sheen.
local _, ns = ...

local Media = {}
ns.Media = Media

local BASE = "Interface\\AddOns\\HIVEFarm\\Media\\"
Media.FONT_BODY   = BASE .. "Fonts\\Inter-Regular.ttf"
Media.FONT_STRONG = BASE .. "Fonts\\Inter-SemiBold.ttf"
-- The two above are fitted to small text (tools/build_fonts.py); from this size on Inter stands as it was drawn.
Media.FONT_LARGE  = BASE .. "Fonts\\Inter-SemiBold-Large.ttf"
Media.LARGE_FROM  = 16
-- Titles and small caps of the window, as in HIVE Guild Tools and HIVE Combat. Only for HIVE's own
-- words: item, zone and player names stay on Inter.
Media.FONT_TITLE  = BASE .. "Fonts\\BigShouldersDisplay-Black.ttf"
Media.FONT_SECTION = BASE .. "Fonts\\BarlowCondensed-BoldCaps.ttf"

Media.ICON = BASE .. "Brand\\icon"
Media.ICON_ROUND = BASE .. "Brand\\icon-round"
Media.ICON_FRAMELESS = BASE .. "Brand\\icon-frameless"
Media.SIGNET = BASE .. "Brand\\signet"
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

local TRILINEAR_OK = {
    [Media.ICON] = true,
    [Media.ICON_ROUND] = true,
    [Media.ICON_FRAMELESS] = true,
    [Media.SIGNET] = true,
    [Media.CHAT_ICON] = true,
    [Media.HEADER] = true,
    [Media.WORDMARK] = true,
    [Media.SHEEN] = true,
    [Media.CIRCLE] = true,
    [Media.RING] = true,
}

local iconCache = {}
function Media.Icon(name)
    if not name then return nil end
    local path = iconCache[name]
    if not path then
        path = BASE .. "Icons\\" .. name
        iconCache[name] = path
        TRILINEAR_OK[path] = true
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
    if ns.PlainStr(path) and (TRILINEAR_OK[path]
        or (path:find(BASE, 1, true) == 1 and path:find(ZONES_PREFIX, 1, true) ~= 1)) then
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

-- Beside the written name stands the horse alone. The micro bar has no name, so there it carries its sack.
local HORSE = { { 23, 2, 1, 20 }, { 28, 24, 1, 26 }, { 32, 52, 1, 30 }, { 36.5, 84, 1, 34 }, { 46, 84, 37, 39 } }
local SACK = { { 23, 2, 37, 20 }, { 28, 24, 37, 26 }, { 36, 52, 37, 30 } }
local HEAD_SIZE = { micro = 20, compact = 26, window = 34 }

function Media.SetHeader(parent, icon, title, mode)
    local scale = 1 / ns.UI.Pixel(parent)
    local size = HEAD_SIZE[mode] or 26
    local pixels = size * scale
    local rects = mode == "micro" and SACK or HORSE
    local set
    for i = 1, #rects do
        local r = rects[i]
        if pixels < r[1] then
            set = smallRect(icon, r[2], r[3], r[4], r[4])
            break
        end
    end
    icon:SetSize(size, size)
    if not set then
        Media.SetTex(icon, mode == "micro" and Media.ICON_FRAMELESS or Media.SIGNET)
        icon:SetTexCoord(0, 1, 0, 1)
    end
    if not title then return end
    local w, h = 60, 14
    title:SetSize(w, h)
    local width = w * scale
    local sourceW, top, sourceH
    if width < 64 then
        sourceW, top, sourceH = 60, 75, 14
    elseif width < 79 then
        sourceW, top, sourceH = 68, 90, 16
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

for k, v in pairs(ZONE_ICONS) do
    ZONE_ICONS[k] = ICON_PREFIX .. v
end

local zonePathCache = {}
local function staticIcon(art, name)
    if art then
        if art.icon then return art.icon end
        local p = zonePathCache[art.zone]
        if not p then
            p = ZONES_PREFIX .. art.zone
            zonePathCache[art.zone] = p
        end
        return p
    end
    local norm = ns.Instances.NormalizedName(name)
    return norm and ZONE_ICONS[norm] or nil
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
        return tex._farmZone ~= false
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
    if not path then
        tex._farmZone, tex._farmZoneName, tex._farmZoneKey = false, name, key
        return false
    end
    if Media.SetTex(tex, path) == false then
        if not art or not art.icon or not art.zone then return false end
        local zp = zonePathCache[art.zone]
        if not zp then
            zp = ZONES_PREFIX .. art.zone
            zonePathCache[art.zone] = zp
        end
        if Media.SetTex(tex, zp) == false then return false end
    end
    tex._farmZone, tex._farmZoneName, tex._farmZoneKey = token, name, key
    return true
end

-- The client reads a font file only once a text stands in it; until then SetFont can say no (measured for HIVE Combat,
-- 11.11.2026). A face refused gets a text of its own that nobody sees and is asked for again a few times, for two
-- minutes at most: a file new since the client's start does not come before the next one. The texts waiting for it
-- keep their stand-in until then.
local ASK_AGAIN = { 0.5, 1, 2, 4, 8, 16, 30, 60 }
local asked = {}
local function AskAgain(face)
    local wait = asked[face]
    wait.tries = wait.tries + 1
    local delay = ASK_AGAIN[wait.tries]
    wait.due = delay ~= nil and _G.C_Timer ~= nil
    if not wait.due then return end
    _G.C_Timer.After(delay, function()
        wait.due = false
        if not wait.probe:GetFont() then
            pcall(wait.probe.SetFont, wait.probe, face, 12, "")
            pcall(wait.probe.SetText, wait.probe, "HIVE Farm")
        end
        if not wait.probe:GetFont() then return AskAgain(face) end
        local texts = wait.texts
        wait.texts = setmetatable({}, { __mode = "k" })
        for fs, want in pairs(texts) do
            fs._farmFace = nil
            Media.SetFont(fs, want[1], want[2], want[3])
        end
    end)
end
local function WaitFor(face, fs, size, style, flags)
    local wait = asked[face]
    if not wait then
        local probe = UIParent:CreateFontString(nil, "BACKGROUND")
        probe:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
        probe:SetAlpha(0)
        wait = { probe = probe, tries = 0, texts = setmetatable({}, { __mode = "k" }) }
        asked[face] = wait
    end
    wait.texts[fs] = { size, style, flags }
    if not wait.due then AskAgain(face) end
end

-- style: "body" (default) | "strong" | "num" | "caps" | "title" | "section"
function Media.SetFont(fs, size, style, flags)
    if not fs or not fs.SetFont then return end
    local sz = math.max(12, size or 13)
    local face = Media.FONT_BODY
    if style == true or style == "num" or style == "strong" or style == "caps" then
        face = sz >= Media.LARGE_FROM and Media.FONT_LARGE or Media.FONT_STRONG
    elseif style == "title" then
        face = Media.FONT_TITLE
    elseif style == "section" then
        face = Media.FONT_SECTION
    end
    local fl = flags or ""
    if fs._farmFace == face and fs._farmSz == sz and fs._farmFlags == fl then return end
    for _, wait in pairs(asked) do wait.texts[fs] = nil end
    local ok, applied = pcall(fs.SetFont, fs, face, sz, fl)
    if not ok or applied == false then WaitFor(face, fs, size, style, flags) end
    if (not ok or applied == false) and face ~= Media.FONT_BODY and face ~= Media.FONT_STRONG then
        ok, applied = pcall(fs.SetFont, fs, Media.FONT_STRONG, sz, fl)
    end
    if not ok or applied == false then
        local fallback = _G.GameFontNormal and _G.GameFontNormal:GetFont()
        if fallback then pcall(fs.SetFont, fs, fallback, sz, fl) end
        fs._farmFace, fs._farmSz, fs._farmFlags = nil, nil, nil
        return
    end
    fs._farmFace, fs._farmSz, fs._farmFlags = face, sz, fl
end
