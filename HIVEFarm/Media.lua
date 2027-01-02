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
-- One more cut for each size that is used often, by the pixels it covers. Its strokes end on whole pixels
-- there and nowhere else, so any other size on screen stays with the faces above.
local fitted = {
    body = { [12] = BASE .. "Fonts\\Inter-Regular-12.ttf", [13] = BASE .. "Fonts\\Inter-Regular-13.ttf" },
    strong = {},
}
for _, size in ipairs({ 12, 13, 14, 16, 18, 24, 26, 28 }) do
    fitted.strong[size] = BASE .. "Fonts\\Inter-SemiBold-" .. size .. ".ttf"
end
-- Titles and small caps of the window, as in HIVE Guild Tools and HIVE Combat. Only for HIVE's own
-- words: item, zone and player names stay on Inter.
Media.FONT_TITLE  = BASE .. "Fonts\\BigShouldersDisplay-Black.ttf"
Media.FONT_SECTION = BASE .. "Fonts\\BarlowCondensed-BoldCaps.ttf"

-- Both Korean faces belong to the client (Blizzard_Fonts_Shared/Shared/Fonts.xml).
-- Even number fields can contain a unit, a pause reason or a player name.
local korean = ns.isKorean
local koreanFallback = "Fonts\\K_Pagetext.ttf"
if korean then
    local game = "Fonts\\2002.ttf"
    Media.FONT_BODY, Media.FONT_STRONG, Media.FONT_LARGE = game, game, game
    Media.FONT_TITLE, Media.FONT_SECTION = game, game
    fitted.body, fitted.strong = {}, {}
end

Media.ICON = BASE .. "Brand\\icon"
Media.ICON_ROUND = BASE .. "Brand\\icon-round"
Media.ICON_FRAMELESS = BASE .. "Brand\\icon-frameless"
Media.SIGNET = BASE .. "Brand\\signet"
Media.CHAT_ICON = BASE .. "Brand\\icon-64"
Media.HEADER = BASE .. "Brand\\header"
Media.WORDMARK = BASE .. "Brand\\wordmark"
Media.TOUR = BASE .. "Shapes\\instance"
Media.LIGHT = BASE .. "Shapes\\light"
Media.CONTOUR = BASE .. "Shapes\\contour"
Media.GLYPHS = BASE .. "Shapes\\glyphs"
Media.SHEEN = BASE .. "Shapes\\sheen"
Media.CIRCLE = BASE .. "Shapes\\circle"
Media.RING = BASE .. "Shapes\\ring"
Media.SLOT_SOUND = BASE .. "Sounds\\SlotReady.ogg"

Media.RARE_SOUNDS = {
    chime = { soft = BASE .. "Sounds\\Chime1Soft.ogg", normal = BASE .. "Sounds\\Chime1Normal.ogg" },
    double = { soft = BASE .. "Sounds\\NudgeSoft.ogg", normal = BASE .. "Sounds\\NudgeNormal.ogg" },
    tick = { soft = BASE .. "Sounds\\TickSoft.ogg", normal = BASE .. "Sounds\\TickNormal.ogg" },
}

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
    [Media.TOUR] = true,
    [Media.SHEEN] = true,
    [Media.LIGHT] = true,
    [Media.CONTOUR] = true,
    [Media.CIRCLE] = true,
    [Media.RING] = true,
}

-- Plain shapes on the glyph sheet, beside the icons.
local iconCache = { disc = Media.CIRCLE }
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

-- Grid positions shared with build_contours in build_media.py.
local glyphCells = {
    play = 0, pause = 1, plus = 2, clear = 3, reset = 4, lock = 5, bag = 6, target = 7,
    gear = 8, close = 9, collapse = 10, expand = 11, trophy = 12, dungeon = 13,
    ["chevron-up"] = 14, ["chevron-down"] = 15, ["sort-latest"] = 16, ["sort-value"] = 17,
}
local specialCells = {
    dot = { 130, 66, 11, 11 }, wordmark = { 128, 98, 64, 18 },
    horse = { 194, 97, 30, 30 }, sack = { 228, 98, 24, 24 },
}

function Media.SetContour(tex, name)
    local i = glyphCells[name]
    if i then
        local x, y = (i % 8) * 32, math.floor(i / 8) * 32
        tex:SetTexCoord(x / 256, (x + 32) / 256, y / 128, (y + 32) / 128)
        return
    end
    local c = specialCells[name]
    if c then
        tex:SetTexCoord(c[1] / 256, (c[1] + c[3]) / 256, c[2] / 128, (c[2] + c[4]) / 128)
    else
        -- Empty cell while the loot sort button waits for its first item.
        tex:SetTexCoord(0.75, 0.875, 0.5, 0.75)
    end
end

-- Every symbol is drawn for each number of pixels it can cover, so no edge gets
-- filtered away. Same order and same walk as locate() in tools/pixel_icons.py.
local SHEET, FIRST, LAST = 512, 6, 23
local glyphIndex, shelf = {}, {}
-- Additional symbols use the spare strip below the original shelves.
local strip = { bell = 0, volume = SHEET / 2 }
do
    local names = { "bag", "chart", "check", "chevron-down", "chevron-right", "chevron-up", "clear", "close", "coins",
        "collapse", "disenchant", "dungeon", "expand", "gear", "grip", "layout", "lock", "micro", "open",
        "pause", "play", "plus", "radio", "reset", "share", "sort-latest", "sort-value", "stopwatch", "tag",
        "target", "tile", "trophy", "world", "disc" }
    for i, name in ipairs(names) do glyphIndex[name] = i - 1 end
    local y = 0
    for size = FIRST, LAST do
        shelf[size] = y
        y = y + math.ceil(#names / math.floor(SHEET / (size + 1))) * (size + 1)
    end
end

local glyphs = setmetatable({}, { __mode = "k" })

-- Call again after resizing a symbol. Beyond the sheet the regular artwork is scaled.
function Media.FitIcon(tex)
    local name = tex._farmGlyph
    if not name then return end
    local width, unit = tex:GetWidth(), ns.UI.Pixel(tex:GetParent())
    if not ns.PlainNum(width) then width = 0 end
    -- Unless somebody resized it since, go on from the size it was meant to have.
    local kept = tex._farmSet and math.abs(width - tex._farmSet) < 0.001
    if kept then width = tex._farmSize end
    local px = math.floor(width / unit + 0.5)
    if tex._farmFit == px and tex._farmFitName == name and tex._farmUnit == unit and (kept or not tex._farmSet) then return end
    tex._farmFit, tex._farmFitName, tex._farmUnit = px, name, unit
    local index, offset = glyphIndex[name], strip[name]
    if (index or offset) and px >= (name == "disc" and FIRST or 10) and px <= LAST then
        local ok, applied = pcall(tex.SetTexture, tex, Media.GLYPHS, nil, nil, "LINEAR")
        if ok and applied ~= false then
            local x, y
            if offset then
                -- The 10px through 23px drawings each have a one-pixel gutter.
                x, y = offset + (px - 10) * (px + 11) / 2, SHEET - LAST - 1
            else
                local cols = math.floor(SHEET / (px + 1))
                x, y = index % cols * (px + 1), shelf[px] + math.floor(index / cols) * (px + 1)
            end
            local left, right = x / SHEET, (x + px) / SHEET
            if tex._farmMirror then left, right = right, left end
            tex:SetTexCoord(left, right, y / SHEET, (y + px) / SHEET)
            if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(true) end
            -- At 85 % HUD size 12 units are 10.2 pixels, and one side could snap to 10, the other to 11.
            tex._farmSize, tex._farmSet = width, px * unit
            tex:SetSize(px * unit, px * unit)
            return
        end
    end
    if tex._farmSet then
        tex:SetSize(width, width)
        tex._farmSet = nil
    end
    Media.SetTex(tex, Media.Icon(name))
    tex:SetTexCoord(tex._farmMirror and 1 or 0, tex._farmMirror and 0 or 1, 0, 1)
    ns.UI.Unsnap(tex)
end

-- Never set texture coordinates on a symbol directly: they select its drawing on the sheet.
function Media.MirrorIcon(tex)
    tex._farmMirror, tex._farmFit = true, nil
    Media.FitIcon(tex)
end

function Media.RefitIcons()
    for tex in pairs(glyphs) do Media.FitIcon(tex) end
end

function Media.SetIcon(tex, name)
    if not tex then return end
    tex._farmGlyph = name
    glyphs[tex] = true
    Media.FitIcon(tex)
    if tex._farmShade then Media.SetContour(tex._farmShade, name) end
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
    ["하이잘 산"] = "Achievement_Zone_Mount Hyjal",
    ["hyjal"] = "Achievement_Zone_Mount Hyjal",
    ["berg hyjal"] = "Achievement_Zone_Mount Hyjal",
    ["winterspring"] = "Spell_Frost_FrostNova",
    ["여명의 설원"] = "Spell_Frost_FrostNova",
    ["winterquell"] = "Spell_Frost_FrostNova",
    ["eastern plaguelands"] = "Spell_Shadow_PlagueCloud",
    ["동부 역병지대"] = "Spell_Shadow_PlagueCloud",
    ["östliche pestländer"] = "Spell_Shadow_PlagueCloud",
    ["western plaguelands"] = "INV_Misc_Herb_PlagueBloom",
    ["서부 역병지대"] = "INV_Misc_Herb_PlagueBloom",
    ["westliche pestländer"] = "INV_Misc_Herb_PlagueBloom",
    ["silithus"] = "Spell_Nature_InsectSwarm",
    ["실리더스"] = "Spell_Nature_InsectSwarm",
    ["felwood"] = "INV_Misc_Herb_08",
    ["악령의 숲"] = "INV_Misc_Herb_08",
    ["teufelswald"] = "INV_Misc_Herb_08",
    ["burning steppes"] = "INV_Ore_Thorium_02",
    ["불타는 평원"] = "INV_Ore_Thorium_02",
    ["brennende steppe"] = "INV_Ore_Thorium_02",
    ["searing gorge"] = "INV_Ingot_07",
    ["이글거리는 협곡"] = "INV_Ingot_07",
    ["sengende schlucht"] = "INV_Ingot_07",
    ["blasted lands"] = "INV_Misc_Gem_Bloodstone_02",
    ["저주받은 땅"] = "INV_Misc_Gem_Bloodstone_02",
    ["verwüstete lande"] = "INV_Misc_Gem_Bloodstone_02",
    ["un'goro crater"] = "Ability_Hunter_Pet_Raptor",
    ["운고로 분화구"] = "Ability_Hunter_Pet_Raptor",
    ["krater von un'goro"] = "Ability_Hunter_Pet_Raptor",
    ["azshara"] = "INV_Misc_Herb_17",
    ["아즈샤라"] = "INV_Misc_Herb_17",
    ["tanaris"] = "INV_Misc_Dust_02",
    ["타나리스"] = "INV_Misc_Dust_02",
    ["feralas"] = "INV_Misc_Herb_14",
    ["페랄라스"] = "INV_Misc_Herb_14",
    ["deadwind pass"] = "Spell_Shadow_Charm",
    ["죽음의 고개"] = "Spell_Shadow_Charm",
    ["gebirgspass der totenwinde"] = "Spell_Shadow_Charm",
    ["swamp of sorrows"] = "Spell_Nature_Acid_01",
    ["슬픔의 늪"] = "Spell_Nature_Acid_01",
    ["sümpfe des elends"] = "Spell_Nature_Acid_01",
    ["badlands"] = "INV_Stone_10",
    ["황야의 땅"] = "INV_Stone_10",
    ["ödland"] = "INV_Stone_10",
    ["the hinterlands"] = "INV_Feather_05",
    ["동부 내륙지"] = "INV_Feather_05",
    ["hinterlands"] = "INV_Feather_05",
    ["hinterland"] = "INV_Feather_05",
    ["stranglethorn vale"] = "Ability_Mount_JungleTiger",
    ["가시덤불 골짜기"] = "Ability_Mount_JungleTiger",
    ["schlingendorntal"] = "Ability_Mount_JungleTiger",
    ["arathi highlands"] = "Spell_Nature_Cyclone",
    ["아라시 고원"] = "Spell_Nature_Cyclone",
    ["arathihochland"] = "Spell_Nature_Cyclone",
    ["dustwallow marsh"] = "INV_Misc_MonsterScales_15",
    ["먼지진흙 습지대"] = "INV_Misc_MonsterScales_15",
    ["düstermarschen"] = "INV_Misc_MonsterScales_15",
    ["desolace"] = "Spell_Shadow_Contagion",
    ["잊혀진 땅"] = "Spell_Shadow_Contagion",
    ["thousand needles"] = "INV_Stone_06",
    ["버섯구름 봉우리"] = "INV_Stone_06",
    ["tausend nadeln"] = "INV_Stone_06",
    ["alterac mountains"] = "Spell_Frost_IceStorm",
    ["알터랙 산맥"] = "Spell_Frost_IceStorm",
    ["alteracgebirge"] = "Spell_Frost_IceStorm",
    ["hillsbrad foothills"] = "INV_Misc_Herb_03",
    ["힐스브래드 구릉지"] = "INV_Misc_Herb_03",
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

-- The client reads a font file only once a text stands in it (measured in game). Until then SetFont says no, or
-- it says yes and the text has no width: it stays blank even once the file is there, because nothing writes it
-- again (the item names after a login). One hidden probe checks each face on demand, and a text that is
-- blank stands in another face until the client has the right one. It is asked for a few times, for two minutes at
-- most: a file new since the client's start does not come before the next one.
local FONTS_PREFIX = BASE .. "Fonts\\"
local ASK_AGAIN = { 0.1, 0.5, 1, 3, 8, 20, 30, 60 }
local faces = {}
local sharedProbe

local function getProbe()
    if not sharedProbe then
        sharedProbe = UIParent:CreateFontString(nil, "BACKGROUND")
        sharedProbe:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
        sharedProbe:SetAlpha(0)
    end
    return sharedProbe
end

local function Stands(fs)
    local text = fs.GetText and fs:GetText()
    if not ns.PlainStr(text) or text == "" then return true end
    if fs.GetFont and not fs:GetFont() then return false end
    local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
    local width = measure and measure(fs)
    return not ns.PlainNum(width) or width > 0
end

-- A text without any font is an error in the client.
local function Write(fs, text)
    return pcall(fs.SetText, fs, text) and Stands(fs)
end

-- Written again, or the client keeps the blank layout. Input fields have no width of their own and are left alone.
local function Rewrite(fs)
    local text = fs.GetStringWidth and fs:GetText()
    if not ns.PlainStr(text) or text == "" then return true end
    Write(fs, "")
    return Write(fs, text)
end

-- True if the client took the face and the text in it can be read. An empty text only tells whether it has a font.
local function Lay(fs, face, sz, flags)
    local ok, applied = pcall(fs.SetFont, fs, face, sz, flags)
    if not ok or applied == false or (fs.GetFont and not fs:GetFont()) then return false end
    return Rewrite(fs)
end

local function FaceReady(face)
    local wait = faces[face]
    if not wait then
        wait = { tries = 0, texts = setmetatable({}, { __mode = "k" }) }
        faces[face] = wait
    end
    if not wait.ready then
        local probe = getProbe()
        -- The text comes after the face, even a refused one: it is what makes the client read the file.
        local ok, applied = pcall(probe.SetFont, probe, face, 12, "")
        Write(probe, "")
        local wrote = Write(probe, korean and "전리품" or "HIVE Farm")
        wait.ready = ok and applied ~= false and wrote
    end
    return wait.ready
end

local function StandIn(fs, face, sz, flags)
    -- A Latin replacement can give a mixed name a positive width while losing all of its Hangul.
    if korean then
        local ready = FaceReady(koreanFallback)
        fs._farmNoHangul = true
        if Lay(fs, koreanFallback, sz, flags) and ready then
            fs._farmNoHangul = nil
            return true
        end
        if not fs:GetFont() and _G.GameFontNormal then pcall(fs.SetFontObject, fs, _G.GameFontNormal) end
        return false
    end
    -- After an update without a new start the client lacks the newest files. The same letters at 13 come closest.
    local plain = Media.Face(sz, fs._farmStyle)
    if plain ~= face and Lay(fs, plain, sz, flags) then return true end
    if face ~= Media.FONT_STRONG and Lay(fs, Media.FONT_STRONG, sz, flags) then return true end
    local object = _G.GameFontNormal
    local game = object and object:GetFont()
    if game and Lay(fs, game, sz, flags) then return true end
    -- Another addon's file may stand behind the game's font and be refused as well. The object itself never is.
    if not object or fs:GetFont() or not pcall(fs.SetFontObject, fs, object) then return false end
    return Rewrite(fs)
end

local function AskAgain(face)
    local wait = faces[face]
    if wait.due or not next(wait.texts) then return end
    wait.tries = wait.tries + 1
    local delay = ASK_AGAIN[wait.tries]
    if not delay or not _G.C_Timer then return end
    wait.due = true
    _G.C_Timer.After(delay, function()
        wait.due = false
        if not next(wait.texts) then return end
        local ready, changed = FaceReady(face), false
        for fs, want in pairs(wait.texts) do
            if ready and Lay(fs, face, want[1], want[2]) then
                fs._farmNoHangul = nil
                fs._farmReady = true
                fs._farmLastText = nil
                wait.texts[fs] = nil
                changed = true
            elseif (fs._farmNoHangul or not Stands(fs)) and StandIn(fs, face, want[1], want[2]) then
                fs._farmReady = nil
                fs._farmLastText = nil
                changed = true
            end
        end
        if next(wait.texts) then AskAgain(face) end
        -- Other faces have other widths
        if changed then ns.Emit("FONTS_CHANGED") end
    end)
end

local function WaitFor(fs, face, sz, flags)
    faces[face].texts[fs] = { sz, flags }
    AskAgain(face)
end

-- Built-in client fonts (never bundled) plus optional LibSharedMedia-3.0 fonts when present.
local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
local BUILTIN_FONTS
if korean then
    BUILTIN_FONTS = {
        { name = "굵은 글꼴", path = "Fonts\\2002B.TTF" },
        { name = "데미지 글꼴", path = "Fonts\\K_Damage.ttf" },
        { name = "퀘스트 글꼴", path = "Fonts\\K_Pagetext.ttf" },
    }
elseif locale == "ruRU" then
    BUILTIN_FONTS = {
        { name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
        { name = "Friz Quadrata TT", path = "Fonts\\FRIZQT___CYR.TTF" },
        { name = "Morpheus", path = "Fonts\\MORPHEUS_CYR.TTF" },
        { name = "Skurri", path = "Fonts\\SKURRI_CYR.TTF" },
    }
else
    BUILTIN_FONTS = {
        { name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
        { name = "Friz Quadrata TT", path = "Fonts\\FRIZQT__.TTF" },
        { name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
        { name = "Skurri", path = "Fonts\\skurri.ttf" },
    }
end

local builtinByName = {}
for _, entry in ipairs(BUILTIN_FONTS) do
    builtinByName[entry.name] = entry.path
end

local lsm, lsmHooked
local lastHudFontPath

local function onLSMChange(_, mediaType)
    if mediaType ~= "font" then return end
    Media.RefreshHudFonts()
end

local function getLSM()
    if lsm then return lsm end
    local stub = _G.LibStub
    if not stub then return nil end
    local ok, lib = pcall(stub, "LibSharedMedia-3.0", true)
    if not ok or type(lib) ~= "table" or type(lib.Fetch) ~= "function" then return nil end
    lsm = lib
    if not lsmHooked and type(lib.RegisterCallback) == "function" then
        lsmHooked = true
        pcall(lib.RegisterCallback, Media, "LibSharedMedia_Registered", onLSMChange)
        pcall(lib.RegisterCallback, Media, "LibSharedMedia_SetGlobal", onLSMChange)
    end
    return lsm
end

local function lsmFontPath(lib, name)
    if type(lib.HashTable) == "function" then
        local hok, tbl = pcall(lib.HashTable, lib, "font")
        if hok and type(tbl) == "table" then
            local direct = tbl[name]
            return (ns.PlainStr(direct) and direct ~= "") and direct or nil
        end
    end
    local ok, path = pcall(lib.Fetch, lib, "font", name, true)
    if ok and ns.PlainStr(path) and path ~= "" then return path end
    return nil
end

function Media.HudFontPath(key)
    local name = key
    if name == nil then
        name = ns.db and ns.db.hud and ns.db.hud.font or ""
    end
    if not ns.PlainStr(name) or name == "" then return nil, true end
    local lib = getLSM()
    if lib then
        local path = lsmFontPath(lib, name)
        if path then return path, true end
    end
    local builtin = builtinByName[name]
    if builtin then return builtin, true end
    return nil, false
end

function Media.ListHudFonts()
    local seen, items = {}, {}
    local function add(name, path)
        if not ns.PlainStr(name) or name == "" or not ns.PlainStr(path) or path == "" then return end
        if seen[name] then return end
        seen[name] = true
        items[#items + 1] = { key = name, label = name, path = path }
    end
    local lib = getLSM()
    if lib and type(lib.List) == "function" then
        local ok, names = pcall(lib.List, lib, "font")
        if ok and type(names) == "table" then
            for i = 1, #names do
                local name = names[i]
                add(name, lsmFontPath(lib, name))
            end
        end
    end
    for _, entry in ipairs(BUILTIN_FONTS) do
        add(entry.name, entry.path)
    end
    table.sort(items, function(a, b)
        local la, lb = a.label:lower(), b.label:lower()
        if la ~= lb then return la < lb end
        return a.label < b.label
    end)
    local defaultLabel = (ns.L and ns.L.FONT_DEFAULT) or "HIVE (Default)"
    table.insert(items, 1, { key = "", label = defaultLabel, path = Media.FONT_STRONG })
    return items
end

local function isHudFont(fs)
    if fs._farmHud ~= nil then return fs._farmHud end
    local p = fs.GetParent and fs:GetParent()
    for _ = 1, 8 do
        if not p or p == UIParent then break end
        if p._farmHudFont then
            fs._farmHud = true
            return true
        end
        p = p.GetParent and p:GetParent()
    end
    fs._farmHud = false
    return false
end

-- style: "body" (default) | "strong" | "num" | "caps" | "title" | "section"
-- unit: how many UI units a pixel measures where the text stands (UI.Pixel). Without it no cut for one size.
function Media.Face(sz, style, unit, isHud)
    if isHud and style ~= "title" then
        local custom = Media.HudFontPath()
        if custom then return custom end
    end
    local px = unit and math.floor(sz / unit + 0.5) or 0
    if unit and math.abs(px * unit - sz) > 0.01 * unit then px = 0 end
    if style == true or style == "num" or style == "strong" or style == "caps" then
        return fitted.strong[px] or (sz >= Media.LARGE_FROM and Media.FONT_LARGE or Media.FONT_STRONG)
    elseif style == "title" then
        return Media.FONT_TITLE
    elseif style == "section" then
        return Media.FONT_SECTION
    end
    return fitted.body[px] or Media.FONT_BODY
end

local texts = setmetatable({}, { __mode = "k" })

-- Detach temporary preview FontStrings (e.g. font picker rows on close) so broken
-- third-party LSM faces do not keep retry timers or refit entries alive.
function Media.UnwatchFont(fs)
    if not fs then return end
    for _, wait in pairs(faces) do
        wait.texts[fs] = nil
    end
    texts[fs] = nil
    fs._farmFace, fs._farmLastText, fs._farmReady = nil, nil, nil
end

function Media.SetFont(fs, size, style, flags, customFace)
    if not fs or not fs.SetFont then return end
    local sz = math.max(12, size or 13)
    local override = ns.PlainStr(customFace) and customFace ~= "" and customFace or nil
    local face = override or Media.Face(sz, style, ns.UI.Pixel(fs:GetParent()), isHudFont(fs))
    local fl = flags or ""
    fs._farmStyle = style
    fs._farmCustomFace = override
    texts[fs] = true
    if fs._farmFace == face and fs._farmSz == sz and fs._farmFlags == fl then return end
    fs._farmFace, fs._farmSz, fs._farmFlags = face, sz, fl
    fs._farmBundled = (not korean) and (face:find(FONTS_PREFIX, 1, true) == 1)
    fs._farmLastText, fs._farmReady = nil, nil
    for _, wait in pairs(faces) do wait.texts[fs] = nil end
    local ready = FaceReady(face)
    fs._farmNoHangul = nil
    local laid = ready and Lay(fs, face, sz, fl)
    if laid and not fs._farmNoHangul then
        fs._farmReady = true
    elseif not laid then
        StandIn(fs, face, sz, fl)
    end
    if not laid or not ready then WaitFor(fs, face, sz, fl) end
end

function Media.RefreshHudFonts(force)
    local path = Media.HudFontPath()
    if not force and path == lastHudFontPath then return end
    lastHudFontPath = path
    if path then FaceReady(path) end
    for fs in pairs(texts) do
        if fs._farmSz and isHudFont(fs) and not fs._farmCustomFace then
            Media.SetFont(fs, fs._farmSz, fs._farmStyle, fs._farmFlags)
        end
    end
    ns.Emit("FONTS_CHANGED")
end

function Media.OnAddonLoaded()
    if not lsm and getLSM() then
        Media.RefreshHudFonts()
    end
end

-- After a change of the UI or HUD scale: symbols and texts cover other pixels.
function Media.Refit()
    Media.RefitIcons()
    for fs in pairs(texts) do
        if fs._farmSz then Media.SetFont(fs, fs._farmSz, fs._farmStyle, fs._farmFlags, fs._farmCustomFace) end
    end
end

-- For a text that must not go missing: false if the client cannot draw it in any face right now.
function Media.SetText(fs, text)
    local plainText = not ns.IsSecret(text) and (text == nil or type(text) == "string" or ns.PlainNum(text))
    if plainText and fs._farmReady and not fs._farmNoHangul then
        if fs._farmLastText == text then
            if not fs.GetText then return true end
            local cur = fs:GetText()
            if ns.PlainStr(cur) and cur == text then return true end
        end
        -- Skip glyph width probing only when the face is already verified: bundled HIVE fonts
        -- (not koKR) or pure printable ASCII. Never skip Stands() on foreign LSM faces with non-ASCII.
        if not korean and (not fs.GetFont or fs:GetFont()) then
            local fast = text == nil or text == "" or fs._farmBundled
                or (ns.PlainStr(text) and not text:find("[^\32-\126]"))
            if fast and pcall(fs.SetText, fs, text) then
                fs._farmLastText = text
                return true
            end
        end
    end
    if Write(fs, text) and not fs._farmNoHangul then
        fs._farmLastText = plainText and text or nil
        local face = fs._farmFace
        if face and faces[face] and faces[face].ready then fs._farmReady = true end
        return true
    end
    fs._farmLastText, fs._farmReady = nil, nil
    local face, sz, fl = fs._farmFace, fs._farmSz, fs._farmFlags
    if not face then return false end
    WaitFor(fs, face, sz, fl)
    -- Without any font until now the text was not even taken
    return StandIn(fs, face, sz, fl) and Write(fs, text)
end

-- As early as the client allows, so that the files are there when the HUD is built
ns.On("DB_READY", function()
    local hudPath = Media.HudFontPath()
    lastHudFontPath = hudPath
    if hudPath then FaceReady(hudPath) end
    if korean then FaceReady(Media.FONT_BODY); return end
    for _, face in ipairs({ Media.FONT_BODY, Media.FONT_STRONG, Media.FONT_LARGE, Media.FONT_TITLE, Media.FONT_SECTION }) do
        FaceReady(face)
    end
    for _, sizes in pairs(fitted) do
        for _, face in pairs(sizes) do FaceReady(face) end
    end
end)

-- A long loading screen may use up all the asking. Behind each one it starts over for the texts still waiting.
ns.On("LOGIN_UI", function()
    getLSM()
    Media.RefreshHudFonts()
    ns.RegisterEvent("UI_SCALE_CHANGED", Media.Refit)
    ns.RegisterEvent("DISPLAY_SIZE_CHANGED", Media.Refit)
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        for face, wait in pairs(faces) do
            if next(wait.texts) then
                wait.tries = 0
                AskAgain(face)
            end
        end
    end)
end)
