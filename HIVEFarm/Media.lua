-- Media.lua: OFL Inter + Barlow Condensed (same crisp typography as HIVE Guild Tools — never Expressway),
-- chosen 2C brand logo, custom vector UI icons and obsidian sheen.
local _, ns = ...

local Media = {}
ns.Media = Media

local BASE = "Interface\\AddOns\\HIVEFarm\\Media\\"
Media.FONT_BODY   = BASE .. "Fonts\\Inter-Regular.ttf"
Media.FONT_STRONG = BASE .. "Fonts\\Inter-SemiBold.ttf"
Media.FONT_NUM    = BASE .. "Fonts\\Inter-SemiBold.ttf"
Media.FONT_CAPS   = BASE .. "Fonts\\BarlowCondensed-BoldCaps.ttf"
Media.FONT_COND   = BASE .. "Fonts\\BarlowCondensed-Bold.ttf"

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

-- style: "body" (default) | "strong" | "num" | "caps" | "cond"
-- Uses crisp Inter-SemiBold for small caps/labels (12-14px) so headings never blur on WoW UI scales.
function Media.SetFont(fs, size, style, flags)
    if not fs or not fs.SetFont then return end
    local sz = math.max(12, size or 13)
    local face = Media.FONT_BODY
    if style == true or style == "num" or style == "strong" or style == "caps" then
        face = Media.FONT_STRONG
    elseif style == "cond" then
        face = sz >= 16 and Media.FONT_COND or Media.FONT_STRONG
    end
    local ok = pcall(fs.SetFont, fs, face, sz, flags or "")
    if not ok then
        local fallback = _G.GameFontNormal and _G.GameFontNormal:GetFont()
        if fallback then pcall(fs.SetFont, fs, fallback, sz, flags or "") end
    end
end
